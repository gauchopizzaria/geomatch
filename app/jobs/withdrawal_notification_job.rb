# Push para quem pediu o saque, nos três canais (Web Push / APNs / FCM, via
# BulkPushSender com uma pessoa só):
#   paid     → "Saque concluído 💰  R$ 300,00 já está na sua conta."
#   returned → o admin devolveu o valor para a carteira (ex.: chave Pix inválida)
#   rejected → o pedido foi recusado e o valor voltou para a carteira
# Tocar no aviso abre a Carteira. Canal sem configuração é pulado sem erro.
class WithdrawalNotificationJob < ApplicationJob
  queue_as :default

  def perform(withdrawal_request_id, event)
    withdrawal = WithdrawalRequest.includes(:user).find_by(id: withdrawal_request_id)
    return unless withdrawal&.user

    title, body = message_for(withdrawal, event.to_s)
    return if title.nil?

    sender = BulkPushSender.new(title: title, body: body, url: "/carteira", tag: "withdrawal-#{withdrawal.id}")
    sender.deliver([ withdrawal.user ])
  rescue StandardError => e
    Rails.logger.error "[WithdrawalNotificationJob] Falha ao avisar saque=#{withdrawal_request_id} (#{event}): #{e.class}: #{e.message}"
  ensure
    sender&.close
  end

  private

  def message_for(withdrawal, event)
    amount = Money.new(withdrawal.amount_cents, "BRL").format
    reason = withdrawal.admin_notes.presence

    case event
    when "paid"
      [ "Saque concluído 💰", "#{amount} já está na sua conta." ]
    when "returned"
      [ "Saque devolvido para a carteira", [ "#{amount} voltaram para o seu saldo no GeoMatch.", reason && "Motivo: #{reason}." ].compact.join(" ") ]
    when "rejected"
      [ "Saque não aprovado", [ "#{amount} continuam no seu saldo no GeoMatch.", reason && "Motivo: #{reason}." ].compact.join(" ") ]
    end
  end
end
