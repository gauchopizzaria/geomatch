# Rede de segurança das assinaturas no cartão: confere no Mercado Pago as que podem ter
# mudado sem o webhook chegar (cobrança do mês já devia ter acontecido, ou assinatura
# criada há pouco ainda pendente). Agendado em config/recurring.yml.
class SyncSubscriptionsJob < ApplicationJob
  queue_as :default

  def perform
    service = MercadoPago::SubscriptionService.new

    candidates.find_each do |subscription|
      service.sync!(subscription)
    rescue StandardError => e
      Rails.logger.warn "[SyncSubscriptions] #{subscription.mp_preapproval_id}: #{e.class}: #{e.message}"
    end
  end

  private

  def candidates
    due     = Subscription.where(status: %w[authorized paused]).where("next_payment_date IS NULL OR next_payment_date < ?", 1.hour.ago)
    fresh   = Subscription.pending.where(created_at: 2.days.ago..)
    stale   = Subscription.authorized.where("last_synced_at IS NULL OR last_synced_at < ?", 1.day.ago)
    due.or(fresh).or(stale).where.not(mp_preapproval_id: nil)
  end
end
