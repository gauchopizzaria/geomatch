# Gerencia o ciclo de vida de uma solicitação de saque (WithdrawalRequest):
# criação (com as regras de negócio de valor mínimo e limite de frequência) e
# as transições administrativas (aprovar / rejeitar / marcar como pago), sempre
# mantendo `user_wallets.pending_withdrawal_cents` consistente com o estado real.
class WithdrawalService
  class InsufficientBalanceError < StandardError; end
  class MinimumAmountError       < StandardError; end
  class RateLimitedError         < StandardError; end
  class InvalidStateError        < StandardError; end
  class MissingPixKeyError       < StandardError; end
  class IdentityRequiredError    < StandardError; end
  class HolderIdentityError      < StandardError; end

  # Regras da tela "Como funcionam os Mimos?": saque a partir do mínimo, via Pix, para
  # uma chave do próprio usuário (CPF, celular, e-mail ou aleatória); mimo recebido só
  # pode ser sacado 2 dias depois (UserWallet::RECEIVED_MIMO_HOLD).
  #
  # "Chave do próprio usuário": no 1º saque ele informa nome completo e CPF (o nome tem
  # que ser o do perfil). Chave CPF precisa ser esse CPF. Para as outras, a API do Inter
  # não diz de quem é a chave antes de pagar — o admin confere no app do Inter (com
  # aprovação ligada na integração, o nome de quem recebe aparece antes de aprovar).
  MINIMUM_AMOUNT_CENTS = 30_000 # R$ 300,00 — padrão (a Central pode mudar: AppConfig)

  # Teto do mínimo configurável pelos painéis (trava contra digitar 30000 em vez de 300,00)
  MINIMUM_CAP_CENTS = 1_000_000 # R$ 10.000,00

  def self.minimum_amount_cents
    AppConfig.mimo(:min_withdrawal_cents).to_i
  end
  COOLDOWN             = 24.hours

  # pix_key/pix_key_type são opcionais aqui: se omitidos, usa o que estiver
  # salvo em user_wallets (ver WalletsController#update_pix_key).
  #
  # closing_account: saque para encerrar a conta (AccountClosure). Libera abaixo do mínimo
  # e sem a espera de 24h, mas só do saldo inteiro, sem outro saque em andamento e sem
  # Mimo no prazo de liberação — e uma vez só. A solicitação nasce com a nota
  # CLOSING_NOTE para o admin ver o motivo antes de aprovar.
  CLOSING_NOTE = "Saque para encerramento de conta (liberado abaixo do mínimo)"

  def self.request!(user:, amount_cents:, pix_key: nil, pix_key_type: nil, holder_name: nil, holder_cpf: nil,
                    closing_account: false)
    new(user: user, amount_cents: amount_cents, pix_key: pix_key, pix_key_type: pix_key_type,
        holder_name: holder_name, holder_cpf: holder_cpf, closing_account: closing_account).request!
  end

  # Aprovação apenas sinaliza a decisão — o dinheiro continua reservado em
  # pending_withdrawal_cents até o pagamento via PIX ser confirmado (mark_paid!).
  # Dispara o ProcessWithdrawalJob, que executa a movimentação no MP e chama
  # mark_paid! de forma assíncrona.
  def self.approve!(withdrawal_request, admin:)
    raise InvalidStateError, "solicitação não está mais pendente" unless withdrawal_request.may_approve?

    withdrawal_request.update!(processed_by: admin)
    withdrawal_request.approve!
    ProcessWithdrawalJob.perform_later(withdrawal_request.id)
    withdrawal_request
  end

  # Rejeição libera a reserva: o valor volta a ficar disponível na carteira do usuário.
  def self.reject!(withdrawal_request, admin:, reason: nil)
    raise InvalidStateError, "solicitação não está mais pendente" unless withdrawal_request.may_reject?

    ActiveRecord::Base.transaction do
      release_pending_reservation!(withdrawal_request)
      withdrawal_request.update!(processed_by: admin, admin_notes: reason)
      withdrawal_request.reject!
    end
    WithdrawalNotificationJob.perform_later(withdrawal_request.id, "rejected")
    withdrawal_request
  end

  # Saque já aprovado que não vai ser pago (chave inválida, chave de outra pessoa, envio
  # que falhou): o valor reservado volta para o saldo do usuário.
  # Nunca devolve um Pix que o banco confirmou ou ainda está processando — isso pagaria
  # duas vezes. Envio com falha ambígua (sem resposta do banco) o admin confere no app
  # do banco antes; o painel avisa.
  def self.return_to_wallet!(withdrawal_request, admin:, reason: nil)
    raise InvalidStateError, "só saques aprovados e ainda não pagos podem voltar para a carteira" unless withdrawal_request.may_return_to_wallet?
    raise InvalidStateError, "este Pix já foi pago pelo banco" if withdrawal_request.payout_status == "succeeded"
    if withdrawal_request.payout_in_flight?
      raise InvalidStateError, "o #{PixPayoutService.provider_label} ainda está processando este Pix — use Atualizar status primeiro"
    end

    ActiveRecord::Base.transaction do
      release_pending_reservation!(withdrawal_request)
      withdrawal_request.update!(processed_by: admin, admin_notes: reason, payout_status: "returned")
      withdrawal_request.return_to_wallet!
    end
    WithdrawalNotificationJob.perform_later(withdrawal_request.id, "returned")
    withdrawal_request
  end

  # Pagamento confirmado (PIX enviado): agora sim debita definitivamente o saldo.
  def self.mark_paid!(withdrawal_request, admin:)
    raise InvalidStateError, "solicitação precisa estar aprovada" unless withdrawal_request.may_mark_paid?

    ActiveRecord::Base.transaction do
      wallet = withdrawal_request.user.wallet
      wallet.with_lock do
        wallet.update!(
          balance_cents: wallet.balance_cents - withdrawal_request.amount_cents,
          pending_withdrawal_cents: wallet.pending_withdrawal_cents - withdrawal_request.amount_cents,
          lifetime_withdrawn_cents: wallet.lifetime_withdrawn_cents + withdrawal_request.amount_cents
        )
      end
      withdrawal_request.update!(processed_by: admin)
      withdrawal_request.mark_paid!
    end
    WithdrawalNotificationJob.perform_later(withdrawal_request.id, "paid")
    withdrawal_request
  end

  def self.release_pending_reservation!(withdrawal_request)
    wallet = withdrawal_request.user.wallet
    wallet.with_lock do
      wallet.update!(pending_withdrawal_cents: wallet.pending_withdrawal_cents - withdrawal_request.amount_cents)
    end
  end
  private_class_method :release_pending_reservation!

  def initialize(user:, amount_cents:, pix_key:, pix_key_type: nil, holder_name: nil, holder_cpf: nil,
                 closing_account: false)
    @closing_account = closing_account == true
    @user         = user
    @amount_cents = amount_cents.to_i
    @pix_key      = pix_key
    @pix_key_type = pix_key_type
    @holder_name  = holder_name
    @holder_cpf   = holder_cpf
  end

  def request!
    validate_identity!
    if closing_account
      validate_closing_account!
    else
      validate_minimum!
      validate_rate_limit!
    end

    ActiveRecord::Base.transaction do
      wallet = user.wallet || user.create_wallet!
      resolve_identity!(wallet)
      resolve_pix_key!(wallet)

      # with_lock: garante que duas solicitações simultâneas do mesmo usuário não
      # leiam o mesmo available_balance_cents "velho" e ambas passem no cheque de saldo.
      wallet.with_lock do
        if amount_cents > wallet.available_balance_cents
          raise InsufficientBalanceError, "saldo disponível insuficiente para este saque"
        end

        if amount_cents > wallet.withdrawable_cents
          on_hold = Money.new(wallet.on_hold_cents, "BRL").format
          raise InsufficientBalanceError,
                "#{on_hold} de mimos recebidos ficam disponíveis para saque 2 dias depois do recebimento"
        end

        if closing_account && (amount_cents != wallet.available_balance_cents || wallet.pending_withdrawal_cents.positive?)
          raise InsufficientBalanceError, "para encerrar a conta, saque o saldo inteiro (#{Money.new(wallet.available_balance_cents, 'BRL').format})"
        end

        @withdrawal_request = user.withdrawal_requests.create!(
          amount_cents: amount_cents,
          pix_key: effective_pix_key,
          pix_key_type: effective_pix_key_type,
          holder_name: wallet.payout_holder_name,
          holder_cpf: wallet.payout_holder_cpf,
          admin_notes: (CLOSING_NOTE if closing_account)
        )

        # A chave usada fica salva para o próximo saque
        wallet.update!(pending_withdrawal_cents: wallet.pending_withdrawal_cents + amount_cents,
                       pix_key: effective_pix_key, pix_key_type: effective_pix_key_type)
      end
    end

    withdrawal_request
  end

  private

  attr_reader :closing_account, :user, :amount_cents, :pix_key, :pix_key_type, :holder_name, :holder_cpf,
              :withdrawal_request, :effective_pix_key, :effective_pix_key_type

  # Titular dos saques: informado no 1º saque, travado depois (só o suporte troca —
  # senão quem invadisse a conta trocaria o titular para o próprio nome).
  def resolve_identity!(wallet)
    return if wallet.payout_identity?

    name = holder_name.to_s.squish
    cpf  = holder_cpf.to_s.gsub(/\D/, "")
    raise HolderIdentityError, "informe seu nome completo e CPF para receber o saque" if name.blank? || cpf.blank?
    raise HolderIdentityError, "informe o nome completo (nome e sobrenome)" if name.split.size < 2
    raise HolderIdentityError, "CPF inválido — confira o número" unless PixKey.valid_cpf?(cpf)
    unless PixKey.name_matches_profile?(name, user.username)
      raise HolderIdentityError, "o nome completo precisa ser o mesmo do seu perfil (#{user.username.to_s.split.first})"
    end

    wallet.update!(payout_holder_name: name, payout_holder_cpf: cpf)
  end

  def resolve_pix_key!(wallet)
    type = (pix_key_type.presence || wallet.pix_key_type).to_s
    raw  = pix_key.presence || wallet.pix_key

    raise MissingPixKeyError, "informe a chave Pix para receber o saque" if raw.blank?
    raise MissingPixKeyError, "use uma chave Pix de CPF, celular, e-mail ou aleatória" unless PixKey::TYPES.include?(type)

    key = PixKey.normalize(type, raw)
    raise MissingPixKeyError, "chave Pix (#{PixKey.label(type).downcase}) inválida — confira" if key.nil?
    if type == "cpf" && key != wallet.payout_holder_cpf.to_s.gsub(/\D/, "")
      raise HolderIdentityError, "a chave CPF precisa ser o seu CPF (o mesmo do cadastro de saque)"
    end

    @effective_pix_key      = key
    @effective_pix_key_type = type
  end

  # Dígitos verificadores do CPF (aceita com ou sem pontuação)
  def self.valid_cpf?(value)
    PixKey.valid_cpf?(value)
  end

  # Central de administração: "exigir verificação de identidade para sacar"
  def validate_identity!
    return unless AppConfig.mimo(:kyc_required_to_withdraw) == true
    return if user.verified?

    raise IdentityRequiredError, "verifique sua identidade (documento e selfie) antes de sacar"
  end

  def validate_minimum!
    if amount_cents < self.class.minimum_amount_cents
      raise MinimumAmountError, "o valor mínimo para saque é #{Money.new(self.class.minimum_amount_cents, 'BRL').format}"
    end
  end

  def validate_closing_account!
    raise MinimumAmountError, "não há saldo para sacar" unless amount_cents.positive?
    return unless user.withdrawal_requests.where(admin_notes: CLOSING_NOTE).where.not(status: "rejected").exists?

    raise RateLimitedError, "o saque para encerrar a conta já foi solicitado — fale com o suporte"
  end

  def validate_rate_limit!
    if user.withdrawal_requests.where(created_at: COOLDOWN.ago..).exists?
      raise RateLimitedError, "você já solicitou um saque nas últimas 24 horas"
    end
  end
end
