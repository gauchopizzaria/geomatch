# Rede de segurança das cobranças Pix do Inter (PixChargeService): a cada 5 minutos
# (config/recurring.yml) confere as que ainda não foram pagas — cobre webhook perdido
# ou não registrado e a pessoa que pagou e fechou o app antes da tela confirmar.
# Também encerra as que venceram sem pagamento.
class ReconcilePixChargesJob < ApplicationJob
  queue_as :default

  # Cobrança vive 24h (PixChargeService::EXPIRATION); depois de 2 dias não há o que conferir
  LOOKBACK = 2.days
  BATCH = 100

  def perform
    return unless PixChargeService.enabled?

    Payment.where(provider: "inter", state: %w[created pending])
           .where.not(pix_txid: nil)
           .where(created_at: LOOKBACK.ago..)
           .order(:created_at)
           .limit(BATCH)
           .each do |payment|
      PixChargeService.sync!(payment, force: true)
    rescue StandardError => e
      Rails.logger.error "[ReconcilePixChargesJob] payment=#{payment.id}: #{e.class}: #{e.message}"
    end
  end
end
