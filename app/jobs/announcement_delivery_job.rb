# Dispara um aviso em massa (Announcement) criado no painel admin:
#   1. app aberto: a folha "Novidade" aparece na hora para todo mundo conectado
#      (um único broadcast no stream "announcements" do NotificationChannel);
#   2. push: divide as contas com aparelho em lotes de BATCH_SIZE, cada um num
#      AnnouncementPushBatchJob (rodam em paralelo no Solid Queue).
# Quem não está com o app aberto vê a folha ao abrir (Announcement.pending_for).
class AnnouncementDeliveryJob < ApplicationJob
  queue_as :default

  BATCH_SIZE = 500

  def perform(announcement_id)
    announcement = Announcement.find_by(id: announcement_id)
    return unless announcement&.sending?
    return if announcement.push_batches_total.positive? # já dividido (job repetido)

    if announcement.show_in_app
      ActionCable.server.broadcast(NotificationChannel::ANNOUNCEMENTS_STREAM, announcement.sheet_payload)
    end

    if announcement.send_push
      user_ids = Announcement.push_audience.order(:id).pluck(:id)
      batches  = user_ids.each_slice(BATCH_SIZE).to_a
      announcement.update_columns(push_recipients_count: user_ids.size, push_batches_total: batches.size)
      batches.each { |ids| AnnouncementPushBatchJob.perform_later(announcement.id, ids) }
    end

    announcement.finish_if_done! # sem push (ou ninguém com aparelho): já está enviado
  end
end
