# frozen_string_literal: true

# O que impede uma pessoa de encerrar a própria conta (Passo 10 das correções LGPD).
#
# Apagar o usuário destrói a carteira e os registros ligados a ele (ver associações em
# User). Enquanto o modelo de retenção dos registros financeiros não for aprovado
# (proposta 10.2), a exclusão pelo app fica bloqueada quando:
#   - há saldo na carteira: a pessoa saca via Pix antes, mesmo abaixo do mínimo
#     (WithdrawalService com closing_account: true);
#   - há saque em andamento: espera o Pix ser pago;
#   - há Mimo recebido no prazo de liberação (UserWallet::RECEIVED_MIMO_HOLD);
#   - a pessoa já enviou Mimos pagos: mimo_transactions.sender_id é NOT NULL, então
#     apagar quem enviou apagaria o registro de quem recebeu — o suporte encerra.
#
# Cada bloqueio vem com a mensagem para a tela e, quando existe, a ação que resolve.
class AccountClosure
  Blocker = Struct.new(:code, :message, :action_label, :action_path, keyword_init: true)

  attr_reader :user

  def initialize(user)
    @user = user
  end

  def self.blockers(user)
    new(user).blockers
  end

  def closable?
    blockers.empty?
  end

  def blockers
    @blockers ||= wallet_blockers + mimo_blockers
  end

  private

  def routes
    Rails.application.routes.url_helpers
  end

  def wallet_blockers
    wallet = user.wallet
    return [] unless wallet

    list = []
    pending  = wallet.pending_withdrawal_cents.to_i
    on_hold  = wallet.balance_cents.to_i.positive? ? wallet.on_hold_cents.to_i : 0
    free     = wallet.available_balance_cents.to_i - on_hold

    if pending.positive?
      list << Blocker.new(
        code: :pending_withdrawal,
        message: "Você tem um saque de #{money(pending)} em andamento. Espere o Pix cair para encerrar a conta."
      )
    end

    if on_hold.positive?
      list << Blocker.new(
        code: :mimo_on_hold,
        message: "#{money(on_hold)} de Mimos recebidos ainda estão no prazo de liberação " \
                 "(2 dias depois do recebimento). Depois disso, saque o valor e encerre a conta."
      )
    end

    if free.positive? && pending.zero?
      list << Blocker.new(
        code: :wallet_balance,
        message: "Você tem #{money(free)} na carteira. Saque via Pix antes de encerrar — " \
                 "para encerrar a conta, o saque é liberado mesmo abaixo do mínimo.",
        action_label: "Sacar #{money(free)} via Pix",
        action_path: routes.mimo_withdraw_page_path(encerrar: 1)
      )
    end

    list
  end

  def mimo_blockers
    return [] unless user.mimo_transactions_sent.where(status: %w[completed refunded]).exists?

    [ Blocker.new(
      code: :mimos_sent,
      message: "Você já enviou Mimos. Para não apagar o registro de quem recebeu, " \
               "o encerramento desta conta é feito pelo suporte.",
      action_label: "Falar com o suporte",
      action_path: routes.suporte_path
    ) ]
  end

  def money(cents)
    Money.new(cents, "BRL").format
  end
end
