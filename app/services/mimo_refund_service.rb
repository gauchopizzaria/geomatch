# Estorna uma MimoTransaction já completada: devolve o dinheiro ao remetente via
# Mercado Pago e reverte o crédito que havia sido dado na carteira do destinatário.
#
# A chamada externa (MP) acontece ANTES de qualquer mudança no ledger interno —
# nunca mexemos no saldo do usuário sem confirmação de que o estorno no MP
# realmente aconteceu (efeito externo difícil de reverter vem primeiro).
#
# Se o destinatário já sacou/gastou parte do valor, a reversão não pode deixar
# o saldo negativo (violaria a validação do UserWallet) — o que não puder ser
# recuperado vira um registro em WalletReconciliation para revisão manual.
class MimoRefundService
  require "mercadopago"

  class ConfigurationError < StandardError; end
  class ProviderError      < StandardError; end
  class InvalidStateError  < StandardError; end

  def self.call(mimo_transaction:, reason: nil)
    new(mimo_transaction: mimo_transaction, reason: reason).call
  end

  def initialize(mimo_transaction:, reason: nil)
    @mimo_transaction = mimo_transaction
    @reason           = reason
  end

  def call
    raise InvalidStateError, "só é possível estornar um Mimo com status completed" unless mimo_transaction.may_refund?

    # Voucher (item 16): retirado na loja não estorna sozinho; para retirar, é cancelado
    begin
      voucher = VoucherRules.check_refundable!(mimo_transaction)
    rescue VoucherRules::Error => e
      raise InvalidStateError, e.message
    end

    refund_at_mercado_pago!
    ActiveRecord::Base.transaction do
      voucher ? VoucherRules.cancel_for_refund!(mimo_transaction) : reverse_wallet_credit!
      credit_sender_wallet!
      mimo_transaction.refund!
    end
    mimo_transaction
  rescue ConfigurationError, ProviderError => e
    Rails.logger.error "[MimoRefundService] Falha ao estornar mimo_transaction=#{mimo_transaction.id}: #{e.class}: #{e.message}"
    raise
  end

  private

  attr_reader :mimo_transaction, :reason

  def payment
    mimo_transaction.payment
  end

  def access_token
    ENV["MERCADO_PAGO_ACCESS_TOKEN"].presence ||
      raise(ConfigurationError, "MERCADO_PAGO_ACCESS_TOKEN não configurado")
  end

  def sdk
    @sdk ||= ::Mercadopago::SDK.new(access_token)
  end

  # Sem pagamento no Mercado Pago (Mimo pago com saldo ou por Pix do Inter, que não tem
  # mercado_pago_payment_id) não há estorno externo: credit_sender_wallet! devolve o valor
  # para a carteira de quem enviou. Devolução automática pelo Pix do Inter ainda não existe.
  def refund_at_mercado_pago!
    mp_payment_id = payment&.mercado_pago_payment_id
    unless mp_payment_id.present?
      origin = payment ? "Pix #{payment.provider}" : "saldo da carteira"
      Rails.logger.info "[MimoRefundService] mimo_transaction=#{mimo_transaction.id} sem pagamento no Mercado Pago " \
                        "(#{origin}) — o valor volta para a carteira de quem enviou"
      return
    end

    # refund_data: nil => estorno total (a gem só aceita refund_data como keyword;
    # passar um Hash posicional aqui levantaria ArgumentError).
    result = sdk.refund.create(mp_payment_id)
    response = normalize_response(result)

    raise ProviderError, "Mercado Pago não confirmou o estorno" if response.blank?

    @refunded_externally = true
  rescue ConfigurationError, ProviderError
    raise
  rescue => e
    raise ProviderError, "Falha ao chamar o estorno no Mercado Pago: #{e.message}"
  end

  # Sem estorno no Mercado Pago (pago com saldo ou por Pix do Inter): o valor pago
  # volta para o saldo de quem enviou. Antes, com Payment do Inter, nada voltava.
  def credit_sender_wallet!
    return if @refunded_externally

    wallet = mimo_transaction.sender.wallet || mimo_transaction.sender.create_wallet!
    wallet.with_lock do
      wallet.update!(balance_cents: wallet.balance_cents + mimo_transaction.price_cents)
    end
  end

  # Debita da carteira o que for possível (nunca deixa o saldo negativo); o que
  # não puder ser recuperado (já sacado/gasto) vira um WalletReconciliation.
  def reverse_wallet_credit!
    # Convite por celular ainda não resgatado: ninguém recebeu crédito na carteira
    wallet = mimo_transaction.receiver&.wallet
    return unless wallet

    ActiveRecord::Base.transaction do
      wallet.with_lock do
        original_balance = wallet.balance_cents
        reversible        = [ mimo_transaction.receiver_value_cents, original_balance ].min
        shortfall         = mimo_transaction.receiver_value_cents - reversible
        new_balance       = original_balance - reversible

        wallet.update!(balance_cents: new_balance)

        next unless shortfall.positive?

        WalletReconciliation.create!(
          user_wallet: wallet,
          actual_balance_cents: new_balance,
          expected_balance_cents: new_balance + shortfall,
          notes: "Estorno da MimoTransaction ##{mimo_transaction.id} (#{reason.presence || 'sem motivo informado'}): " \
                 "faltaram R$ #{'%.2f' % (shortfall / 100.0)} para reversão total — destinatário provavelmente já " \
                 "sacou ou gastou parte do valor."
        )
      end
    end
  end

  def normalize_response(result)
    return {} if result.nil?
    return result["response"] if result.is_a?(Hash) && result.key?("response")
    return result[:response]  if result.is_a?(Hash) && result.key?(:response)
    result
  end
end
