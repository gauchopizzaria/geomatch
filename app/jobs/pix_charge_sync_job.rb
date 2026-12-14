# Confere no Inter uma cobrança Pix (PixChargeService.sync!). Enfileirado pelo
# webhook do Inter (/webhooks/inter) — o aviso só dispara a consulta, nunca é
# tratado como prova de pagamento.
class PixChargeSyncJob < ApplicationJob
  queue_as :default

  def perform(payment_id)
    payment = Payment.find_by(id: payment_id)
    return unless payment&.pix_charge?

    PixChargeService.sync!(payment, force: true)
  end
end
