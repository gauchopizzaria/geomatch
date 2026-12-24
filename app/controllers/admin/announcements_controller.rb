# Avisos em massa — /admin/avisos. Uma mensagem para todas as contas (ex.: "Saiu uma
# atualização"), por push e/ou como a folha "Novidade" no app. Ver Announcement.
#
# "Enviar teste para mim" manda só para o admin (push nos aparelhos dele + folha no app
# aberto) e não grava nada. "Enviar para todos" grava o aviso e dispara o
# AnnouncementDeliveryJob — não dá para desfazer.
class Admin::AnnouncementsController < Admin::BaseController
  def index
    @announcement = Announcement.new(send_push: true, show_in_app: true)
    load_page
  end

  def create
    @announcement = Announcement.new(announcement_params.merge(
      status:  "sending",
      sent_by: current_user,
      sent_at: Time.current
    ))
    # Promoção conta só quem autorizou; serviço/segurança, todas as contas
    @announcement.recipients_count = @announcement.audience_scope.count

    if @announcement.save
      AnnouncementDeliveryJob.perform_later(@announcement.id)
      redirect_to admin_announcements_path,
                  notice: "Aviso enviado para #{helpers.pluralize(@announcement.recipients_count, 'conta', plural: 'contas')}. " \
                          "O push sai em segundo plano — acompanhe no histórico."
    else
      load_page
      flash.now[:alert] = @announcement.errors.full_messages.to_sentence
      render :index, status: :unprocessable_entity
    end
  end

  # Prévia de verdade só para quem está enviando
  def test
    @announcement = Announcement.new(announcement_params.merge(status: "sending"))

    if @announcement.valid?
      sent_to = []
      if @announcement.send_push
        sender = BulkPushSender.new(title: @announcement.title, body: @announcement.push_body,
                                    url: @announcement.push_url, tag: "announcement-test")
        totals = begin
          sender.deliver([ current_user ])
        ensure
          sender.close
        end
        sent_to << (totals[:delivered].positive? ? "push enviado para os seus aparelhos" : "push: nenhum aparelho seu recebeu")
      end
      if @announcement.show_in_app
        NotificationChannel.broadcast_to(current_user, **@announcement.sheet_payload(preview: true))
        sent_to << "folha Novidade enviada para o app aberto com a sua conta"
      end
      flash.now[:notice] = "Teste: #{sent_to.join('; ')}. Nada foi enviado para as outras contas."
    else
      flash.now[:alert] = @announcement.errors.full_messages.to_sentence
    end

    load_page
    render :index, status: (@announcement.errors.any? ? :unprocessable_entity : :ok)
  end

  private

  def announcement_params
    keys = [ :title, :body, :link_url, :link_label, :send_push, :show_in_app ]
    keys << :category if Announcement.column_names.include?("category")
    params.require(:announcement).permit(*keys)
  end

  def load_page
    @announcements   = Announcement.includes(:sent_by).recent_first.limit(50)
    @views_by_id     = AnnouncementView.where(announcement_id: @announcements.map(&:id)).group(:announcement_id).count
    @audience_count  = Announcement.audience.count
    @push_count      = Announcement.push_audience.count
    # Quantas contas autorizaram promoções (nil enquanto a migration não for aplicada)
    @marketing_count = Announcement.audience.where(id: UserConsent.granted_user_ids("marketing")).count if UserConsent.available?
    @channels        = BulkPushSender.channels_status
    @my_devices      = my_devices
  end

  def my_devices
    devices = []
    devices << "iPhone" if current_user.apns_token.present?
    devices << "Android" if current_user.fcm_token.present?
    devices << "navegador" if current_user.push_subscriptions.exists?
    devices
  end
end
