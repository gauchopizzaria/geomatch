# app/controllers/notifications_controller.rb
# Tela de Conexões (/notifications): abas "Te deram oi" e "Ois enviados".
# Um oi vale 24 horas (Like::OI_DURATION). Quem já se conectou sai das duas abas e
# fica só em Mensagens. ?aba=enviados abre direto em "Ois enviados" (link "Ver" do
# aviso "Oi enviado para …" do Início).
class NotificationsController < ApplicationController
  before_action :authenticate_user!

  def index
    photo_includes = { avatar_attachment: :blob, album_photos_attachments: :blob }

    # 1. Te deram oi (User#received_like_notifications): só ois valendo. Saem quem
    #    você pulou, conexões, bloqueios e contas banidas. Uma entrada por pessoa.
    @notifications = current_user.received_like_notifications
      .includes(actor: photo_includes)
      .order(created_at: :desc)
      .to_a
      .uniq(&:actor_id)

    # Tempo que falta para cada oi recebido vencer (Like#seconds_left)
    @received_ois = Like.where(id: @notifications.map(&:notifiable_id)).index_by { |like| like.id.to_s }

    # 2. Ois enviados (User#active_sent_ois): valendo, sem conexão, sem bloqueio
    @sent_ois = current_user.active_sent_ois
      .includes(liked: photo_includes)
      .order(created_at: :desc)
      .to_a

    @initial_tab = params[:aba] == "enviados" ? "sent" : "received"

    # Painel de upgrade de quem não pode ver quem deu oi (mockup: Gold). Nome e
    # preço vêm do plano no banco — o painel nunca mostra um preço diferente do
    # que o checkout cobra.
    @upsell_plan = Plan.active.find_by(code: "gold") unless current_user.can_see_who_liked_me?

    # Viu a aba: os ois ficam lidos (o número do menu zera). Só os desta lista —
    # o aviso de Mimo continua como estava.
    current_user.received_like_notifications.where(read_at: nil).update_all(read_at: Time.current)
  end
end
