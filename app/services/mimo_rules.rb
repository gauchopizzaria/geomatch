# Regras dos Mimos editáveis na Central de administração (AppConfig "mimo_settings"),
# aplicadas no começo de todo envio — pelo saldo (MimoWalletPaymentService) ou pelo
# Mercado Pago (MimoPaymentService). Erro sobe como MimoSelection::InvalidError, que os
# controllers já mostram para a pessoa.
module MimoRules
  module_function

  # Mimo para telefone (quem ainda não tem conta): o pagamento e o SMS existem, mas o
  # resgate (quem cria conta pelo convite recebe o valor) e a devolução depois de
  # gift_claim_days, não. Até existirem, o envio fica desligado mesmo que a Central ligue
  # phone_gift_enabled — senão quem paga perde o dinheiro. Ligue só junto com o resgate.
  PHONE_GIFT_READY = false

  def phone_gift_available?
    PHONE_GIFT_READY && AppConfig.mimo(:phone_gift_enabled) == true
  end

  def check_send!(sender:, price_cents:, phone_gift: false)
    raise MimoSelection::InvalidError, "Os Mimos estão desligados no momento." unless AppConfig.app(:mimos_enabled) == true

    if phone_gift && !phone_gift_available?
      raise MimoSelection::InvalidError, "Mandar mimo para um telefone está desligado no momento."
    end

    limit = AppConfig.mimo(:daily_send_limit_cents).to_i
    return unless limit.positive? && sender

    sent_today = MimoTransaction.where(sender_id: sender.id, created_at: 24.hours.ago..)
                                .where.not(status: %w[failed refunded])
                                .sum(:price_cents)
    return if sent_today + price_cents.to_i <= limit

    raise MimoSelection::InvalidError,
          "Você chegou ao limite de #{Money.new(limit, 'BRL').format} em mimos nas últimas 24 horas."
  end
end
