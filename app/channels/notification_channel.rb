class NotificationChannel < ApplicationCable::Channel
  # Avisos em massa do admin (AnnouncementDeliveryJob): um broadcast chega a todos
  # que estão com o app aberto
  ANNOUNCEMENTS_STREAM = "announcements".freeze

  def subscribed
    # O canal se inscreve em um stream específico para o usuário logado
    stream_for current_user
    stream_from ANNOUNCEMENTS_STREAM
  end

  def unsubscribed
    # Any cleanup needed when channel is unsubscribed
  end
end
