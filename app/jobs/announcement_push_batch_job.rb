# Um lote do push de um aviso em massa (ver AnnouncementDeliveryJob). Conta entregues e
# falhas no Announcement (o painel mostra) e, no último lote, marca o aviso como enviado.
class AnnouncementPushBatchJob < ApplicationJob
  queue_as :default

  def perform(announcement_id, user_ids)
    announcement = Announcement.find_by(id: announcement_id)
    return unless announcement

    sender = BulkPushSender.new(
      title: announcement.title,
      body:  announcement.push_body,
      url:   announcement.push_url,
      tag:   "announcement-#{announcement.id}"
    )
    # Banida ou congelada depois do disparo: fica de fora
    users  = Announcement.audience.where(id: user_ids).includes(:push_subscriptions)
    totals = begin
      sender.deliver(users)
    ensure
      sender.close
    end

    Announcement.update_counters(announcement.id,
                                 push_delivered_count: totals[:delivered],
                                 push_failed_count:    totals[:failed],
                                 push_batches_done:    1,
                                 touch:                true)
    announcement.finish_if_done!
  end
end
