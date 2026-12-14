# Cobrança Pix (QR Code / copia e cola) pela API Pix do Banco Inter, para o que a
# pessoa paga DENTRO do app:
#   wallet_deposit  — colocar dinheiro na carteira (WalletDepositService)
#   mimo_purchase   — comprar um Mimo (MimoPaymentService)
#   one_off_message — mensagem avulsa (MercadoPago::OneOffMessageService)
# Assinaturas/planos continuam 100% no Mercado Pago.
#
# Como funciona: cada um desses serviços continua criando o checkout do Mercado Pago
# (que vira a opção "Pagar com cartão"). Com o Inter ligado, attach! cria também uma
# cobrança Pix no Inter para o MESMO Payment, e Payment#checkout_url passa a apontar
# para a nossa tela /pix/:token (QR Code + copia e cola + "Pagar com cartão"). Os
# clientes (web, iOS, Android) não mudam: continuam abrindo o checkout_url.
#
# COMO LIGAR (passo a passo em docs/saques-banco-inter.md, seção "Cobrança Pix"):
#   PIX_CHARGE_PROVIDER=inter
#   INTER_PIX_KEY        — chave Pix da conta PJ no Inter que recebe (CNPJ, e-mail ou aleatória)
#   + as mesmas credenciais/certificado do Inter dos saques (Inter::Client)
#   A integração precisa dos escopos cob.write e cob.read (e webhook.write/webhook.read
#   para registrar o webhook com bin/rails inter:webhook).
# Faltando qualquer peça, enabled? é false e tudo segue só no Mercado Pago, como antes.
#
# Confirmação do pagamento (sync!) — o Inter é a fonte da verdade, nunca o webhook:
#   GET /pix/v2/cob/{txid} → status
#     CONCLUIDA (com o valor pago)        → approve! + crédito (complete!)
#     REMOVIDA_PELO_USUARIO_RECEBEDOR /
#     REMOVIDA_PELO_PSP, ou ATIVA vencida  → cobrança encerrada (reject! se ninguém pagou)
#     ATIVA                                → segue esperando
#   Quem chama sync!: a tela /pix/:token (a cada poucos segundos), o webhook do Inter
#   (/webhooks/inter → PixChargeSyncJob), ReconcilePixChargesJob (a cada 5 min) e a
#   conciliação da carteira (WalletDepositService.sync!).
class PixChargeService
  class Error < StandardError; end

  SCOPES         = "cob.write cob.read".freeze
  WEBHOOK_SCOPES = "webhook.write webhook.read".freeze
  COB_PATH       = "/pix/v2/cob".freeze
  WEBHOOK_PATH   = "/pix/v2/webhook".freeze

  # O mesmo prazo do checkout do Mercado Pago (WalletDepositService::CHECKOUT_EXPIRATION)
  EXPIRATION = 24.hours

  # Depois do vencimento ainda espera um pouco (Pix pago no último minuto)
  EXPIRY_GRACE = 15.minutes

  PAID    = "CONCLUIDA".freeze
  REMOVED = %w[REMOVIDA_PELO_USUARIO_RECEBEDOR REMOVIDA_PELO_PSP].freeze

  PAYMENT_TYPES = %w[wallet_deposit mimo_purchase one_off_message].freeze

  MAX_DESCRIPTION = 140

  # Consulta ao Inter no máximo a cada N segundos por cobrança (a tela faz polling)
  SYNC_THROTTLE = 4.seconds

  def self.enabled?
    ENV["PIX_CHARGE_PROVIDER"].to_s.strip.downcase == "inter" && pix_key.present? && client.configured?
  end

  def self.pix_key
    ENV["INTER_PIX_KEY"].to_s.strip.delete_prefix('"').delete_suffix('"').strip.presence
  end

  def self.client
    Inter::Client.new(log_tag: "PixChargeService")
  end

  # txid do Pix: 26 a 35 letras/números. O UUID do Payment sem hífens (32) — o mesmo
  # Payment sempre gera o mesmo txid, então repetir a criação não duplica a cobrança.
  def self.txid_for(payment)
    payment.id.to_s.delete("-")
  end

  # Chamado pelos serviços de checkout logo depois de criar o Payment (e o checkout
  # do MP). Se o Inter falhar, o pagamento segue só pelo Mercado Pago — nunca quebra
  # a compra.
  def self.attach!(payment, amount_cents:, description:)
    return payment unless enabled? && PAYMENT_TYPES.include?(payment.payment_type)

    new(payment).create!(amount_cents: amount_cents, description: description)
  rescue StandardError => e
    Rails.logger.error "[PixChargeService] Não criei a cobrança Pix no Inter (payment=#{payment.id}): " \
                       "#{e.class}: #{e.message} — seguindo só com o Mercado Pago"
    payment
  end

  # :paid | :waiting | :expired | :unknown
  def self.sync!(payment, force: false)
    return :unknown if payment.pix_txid.blank?

    service = new(payment)
    return service.local_state if !force && service.throttled?

    service.sync!
  end

  # Pago no cartão (Mercado Pago): encerra o QR Code para ninguém pagar duas vezes.
  # Melhor esforço — se falhar, a cobrança vence sozinha em 24h.
  def self.cancel!(payment)
    return if payment.pix_txid.blank?

    response = client.patch("#{COB_PATH}/#{payment.pix_txid}", SCOPES, body: { status: REMOVED.first })
    Rails.logger.info "[PixChargeService] Cobrança #{payment.pix_txid} encerrada (#{response.status})"
  rescue StandardError => e
    Rails.logger.warn "[PixChargeService] Não encerrei a cobrança #{payment.pix_txid}: #{e.class}: #{e.message}"
  end

  # Registra no Inter a URL que recebe os avisos de Pix (bin/rails inter:webhook)
  def self.register_webhook!(url)
    response = client.put("#{WEBHOOK_PATH}/#{ERB::Util.url_encode(pix_key.to_s)}", WEBHOOK_SCOPES, body: { webhookUrl: url })
    body = client.parse(response)
    raise Error, "Inter recusou o webhook (#{response.status}): #{client.error_text(body)}" unless response.success?

    body
  end

  def self.webhook_info
    response = client.get("#{WEBHOOK_PATH}/#{ERB::Util.url_encode(pix_key.to_s)}", WEBHOOK_SCOPES)
    client.parse(response).merge("http_status" => response.status)
  end

  attr_reader :payment

  def initialize(payment)
    @payment = payment
  end

  def create!(amount_cents:, description:)
    cents = amount_cents.to_i
    raise Error, "valor inválido (#{amount_cents.inspect})" unless cents.positive?

    txid = self.class.txid_for(payment)
    body = {
      calendario: { expiracao: EXPIRATION.to_i },
      valor: { original: format("%.2f", cents / 100.0) },
      chave: self.class.pix_key,
      solicitacaoPagador: description.to_s.squish.truncate(MAX_DESCRIPTION, omission: "").presence
    }.compact

    response = client.put("#{COB_PATH}/#{txid}", SCOPES, body: body)
    json = client.parse(response)
    copy_paste = json["pixCopiaECola"].to_s

    unless response.success? && copy_paste.present?
      raise Error, "Inter recusou a cobrança (#{response.status}): #{client.error_text(json)}"
    end

    payment.update!(
      provider: "inter",
      pix_txid: txid,
      pix_copy_paste: copy_paste,
      pix_expires_at: Time.current + EXPIRATION,
      provider_payload: json.except("raw")
    )
    payment
  end

  def sync!
    remember_sync!
    response = client.get("#{COB_PATH}/#{payment.pix_txid}", SCOPES)
    json = client.parse(response)

    unless response.success?
      Rails.logger.warn "[PixChargeService] Consulta da cobrança #{payment.pix_txid} falhou (#{response.status}): #{client.error_text(json)}"
      return local_state
    end

    status = json["status"].to_s.upcase

    if status == PAID && paid_enough?(json)
      complete!(json)
      :paid
    elsif REMOVED.include?(status) || (status == "ATIVA" && expired?)
      close!(json)
      local_state
    else
      local_state
    end
  rescue Inter::ConfigurationError, Faraday::Error => e
    Rails.logger.warn "[PixChargeService] Sem resposta do Inter para #{payment.pix_txid}: #{e.class}: #{e.message}"
    local_state
  end

  # O que já sabemos sem perguntar ao Inter
  def local_state
    payment.reload
    return :paid if settled?
    return :expired if payment.rejected? || expired?

    :waiting
  end

  def throttled?
    Rails.cache.read(throttle_key).present?
  rescue StandardError
    false
  end

  private

  def client
    @client ||= self.class.client
  end

  def throttle_key = [ "pix_charge_sync", payment.id ]

  def remember_sync!
    Rails.cache.write(throttle_key, true, expires_in: SYNC_THROTTLE)
  rescue StandardError
    nil
  end

  def expired?
    payment.pix_expires_at.present? && Time.current > payment.pix_expires_at + EXPIRY_GRACE
  end

  # Pago de verdade = aprovado E o efeito aplicado (crédito / Mimo entregue)
  def settled?
    return false unless payment.approved?

    case payment.payment_type
    when "wallet_deposit" then payment.paid_at.present?
    when "mimo_purchase"  then !payment.mimo_transaction&.pending?
    else true
    end
  end

  # Soma dos Pix recebidos nesta cobrança ≥ valor cobrado
  def paid_enough?(json)
    expected = BigDecimal(json.dig("valor", "original").to_s.presence || "0")
    received = Array(json["pix"]).sum { |pix| BigDecimal(pix.is_a?(Hash) ? pix["valor"].to_s.presence || "0" : "0") }
    received.positive? && received >= expected
  end

  def provider_hash(json)
    { "provider" => "inter", "txid" => payment.pix_txid, "status" => json["status"],
      "valor" => json["valor"], "pix" => json["pix"], "synced_at" => Time.current.iso8601 }
  end

  # Serializado pelo lock do Payment: a tela, o webhook e o job podem chegar juntos,
  # e só UM aprova e credita (mensagem avulsa creditada duas vezes, por exemplo).
  def complete!(json)
    payment.with_lock do
      payment.approve!(provider_hash(json)) if payment.may_approve?
      next unless payment.approved?

      case payment.payment_type
      when "wallet_deposit"
        WalletDepositService.complete!(payment)
      when "mimo_purchase"
        MimoPaymentService.complete!(payment.mimo_transaction) if payment.mimo_transaction
      end
      # one_off_message: o approve! já creditou a mensagem (PaymentStateMachine#set_approve)
    end
    Rails.logger.info "[PixChargeService] Pix recebido — payment=#{payment.id} txid=#{payment.pix_txid} tipo=#{payment.payment_type}"
  end

  # Cobrança encerrada sem pagamento. Só recusa o Payment se o Mercado Pago também
  # não tiver nada em andamento (a pessoa pode ter ido para o cartão).
  def close!(json)
    payment.with_lock do
      next unless payment.created? && payment.mercado_pago_payment_id.blank?

      payment.reject!(provider_hash(json))
      mimo = payment.mimo_transaction
      mimo.mark_failed! if mimo&.may_mark_failed?
    end
  end
end
