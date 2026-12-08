require "stringio"

# Envia o mesmo push para muitas pessoas (avisos em massa do admin) nos três canais do
# app — Web Push (navegador/PWA), APNs (iPhone) e FCM (Android) —, com a mesma
# configuração de PushNotificationJob (mesmas variáveis de ambiente).
#
# Diferente do push do chat (uma pessoa por vez), aqui uma conexão com a Apple e um
# cliente do Firebase servem o lote inteiro. Canal sem configuração é pulado (fica
# registrado em `skipped`). Aparelho que não existe mais é limpo: assinatura web
# apagada, apns_token / fcm_token zerados.
#
#   sender = BulkPushSender.new(title: "...", body: "...", url: "/", tag: "announcement-1")
#   sender.deliver(users)  # => { delivered: 10, failed: 2 } (pessoas, não aparelhos)
#   sender.close
class BulkPushSender
  attr_reader :skipped

  def initialize(title:, body:, url:, tag:)
    @title   = title
    @body    = body
    @url     = url
    @tag     = tag
    @skipped = []
  end

  def self.channels_status
    {
      web_push: ENV["VAPID_PUBLIC_KEY"].present? && ENV["VAPID_PRIVATE_KEY"].present?,
      apns:     ENV["APNS_KEY_P8"].present? && ENV["APNS_KEY_ID"].present? && ENV["APNS_TEAM_ID"].present?,
      fcm:      ENV["FCM_PROJECT_ID"].present?
    }
  end

  # Conta pessoas: entregue se ao menos um aparelho dela recebeu; falha se todos os
  # aparelhos dela falharam.
  def deliver(users)
    totals = { delivered: 0, failed: 0 }

    Array(users).each do |user|
      results = deliver_to(user)
      next if results.empty? # nenhum aparelho num canal configurado

      if results.include?(true)
        totals[:delivered] += 1
      else
        totals[:failed] += 1
      end
    end

    totals
  end

  def close
    @apns&.close
  rescue => e
    Rails.logger.warn "[BulkPush] Erro ao fechar a conexão APNs: #{e.class}: #{e.message}"
  ensure
    @apns = nil
  end

  private

  attr_reader :title, :body, :url, :tag

  def channels
    @channels ||= self.class.channels_status
  end

  # true/false por aparelho tentado
  def deliver_to(user)
    results = []
    results.concat(send_web_push(user)) if channels[:web_push]
    results << send_apns(user) if channels[:apns] && user.apns_token.present?
    results << send_fcm(user)  if channels[:fcm] && user.fcm_token.present?
    results
  end

  # ── Web Push ──────────────────────────────────────────────────────
  def send_web_push(user)
    payload = { title: title, body: body, data: { path: url, app: "GeoMatch" }, tag: tag }.to_json

    user.push_subscriptions.map do |subscription|
      ::WebPush.payload_send(
        message: payload, endpoint: subscription.endpoint, p256dh: subscription.p256dh,
        auth: subscription.auth, vapid: vapid, ssl_timeout: 10, open_timeout: 10, read_timeout: 10
      )
      true
    rescue ::WebPush::ExpiredSubscription, ::WebPush::InvalidSubscription
      subscription.destroy
      false
    rescue => e
      Rails.logger.error "[BulkPush][WebPush] user=#{user.id} subscription=#{subscription.id} #{e.class}: #{e.message}"
      false
    end
  end

  def vapid
    @vapid ||= {
      subject:     ENV.fetch("VAPID_SUBJECT", "mailto:contato@geomatch.app"),
      public_key:  ENV["VAPID_PUBLIC_KEY"],
      private_key: ENV["VAPID_PRIVATE_KEY"]
    }
  end

  # ── APNs (iPhone) ─────────────────────────────────────────────────
  APNS_DEAD_TOKEN = %w[BadDeviceToken Unregistered DeviceTokenNotForTopic].freeze

  def send_apns(user)
    notification                = Apnotic::Notification.new(user.apns_token)
    notification.alert          = { title: title, body: body }
    notification.sound          = "default"
    notification.push_type      = "alert"
    notification.priority       = 10
    notification.custom_payload = { url: url }
    notification.topic          = ENV.fetch("APNS_TOPIC", "br.com.geomatch.app")

    response = apns.push(notification)
    return true if response&.ok?

    reason = response&.body.is_a?(Hash) ? response.body["reason"] : nil
    if response&.status.to_s == "410" || APNS_DEAD_TOKEN.include?(reason)
      user.update_column(:apns_token, nil) # aparelho não existe mais / app desinstalado
    end
    Rails.logger.error "[BulkPush][APNs] user=#{user.id} status=#{response&.status} reason=#{reason}"
    false
  rescue => e
    Rails.logger.error "[BulkPush][APNs] user=#{user.id} #{e.class}: #{e.message}"
    close # conexão pode ter caído: a próxima pessoa abre outra
    false
  end

  def apns
    @apns ||= begin
      pure_base64 = ENV.fetch("APNS_KEY_P8", "")
        .gsub(/-----BEGIN PRIVATE KEY-----/, "")
        .gsub(/-----END PRIVATE KEY-----/, "")
        .gsub(/\s+/, "")
      pem = "-----BEGIN PRIVATE KEY-----\n#{pure_base64.scan(/.{1,64}/).join("\n")}\n-----END PRIVATE KEY-----\n"

      options = { auth_method: :token, cert_path: StringIO.new(pem),
                  key_id: ENV.fetch("APNS_KEY_ID"), team_id: ENV.fetch("APNS_TEAM_ID") }
      if ENV.fetch("APNS_ENV", "production") == "development"
        Apnotic::Connection.development(options)
      else
        Apnotic::Connection.new(options)
      end
    end
  end

  # ── FCM (Android) ─────────────────────────────────────────────────
  def send_fcm(user)
    response = fcm.send_v1(
      token:        user.fcm_token,
      notification: { title: title, body: body },
      data:         { path: url, url: url }
    )
    return true if response[:status_code] == 200

    if response[:status_code] == 404 || response[:body].to_s.include?("UNREGISTERED")
      user.update_column(:fcm_token, nil) # app desinstalado / token trocado
    end
    Rails.logger.error "[BulkPush][FCM] user=#{user.id} status=#{response[:status_code]} body=#{response[:body]}"
    false
  rescue => e
    Rails.logger.error "[BulkPush][FCM] user=#{user.id} #{e.class}: #{e.message}"
    false
  end

  def fcm
    @fcm ||= FCM.new("firebase-credentials.json", ENV["FCM_PROJECT_ID"])
  end
end
