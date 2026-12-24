# Aviso em massa ("Novidade") enviado pelo painel admin (/admin/avisos) a todas as contas,
# por exemplo quando lançamos uma atualização.
#
# Entrega (AnnouncementDeliveryJob):
#   - no app: quem está com o app aberto vê a folha "Novidade" na hora (stream
#     "announcements" do NotificationChannel); quem não está vê ao abrir o app
#     (Announcement.pending_for, renderizado no layout). Uma vez por pessoa: fechar a
#     folha grava um AnnouncementView.
#   - push: iPhone (APNs), Android (FCM) e navegador (Web Push), em lotes
#     (AnnouncementPushBatchJob + BulkPushSender).
#
# Quem recebe: contas não banidas e não congeladas (Announcement.audience). Aviso
# promocional (category "promotional", o padrão) só vai para quem autorizou
# "Novidades e promoções" (UserConsent "marketing"); aviso de serviço ou segurança
# (category "service") vai para todos.
class Announcement < ApplicationRecord
  TITLE_MAX = 60
  BODY_MAX  = 500
  LABEL_MAX = 30
  # Contas criadas depois do aviso não o veem; e um aviso velho não aparece para quem
  # passou muito tempo sem abrir o app.
  SHOW_IN_APP_FOR = 30.days

  STATUSES = %w[scheduled sending sent].freeze
  CATEGORIES = %w[promotional service].freeze
  CATEGORY_LABELS = { "promotional" => "Promoção ou novidade (só quem autorizou)",
                      "service"     => "Serviço ou segurança (todas as contas)" }.freeze
  # Segmento da tela "Comunicação" da Central: { city, plan, gender, inactive_days }
  SEGMENT_KEYS = %w[city plan gender inactive_days].freeze
  GENDER_DB = { "male" => %w[Homem homem Masculino], "female" => %w[Mulher mulher Feminino],
                "non_binary" => [ "Não Binário", "Não binário", "não binário" ] }.freeze

  belongs_to :sent_by, class_name: "User", optional: true
  has_many :views, class_name: "AnnouncementView", dependent: :delete_all

  before_validation :normalize_fields

  validates :title, presence: true, length: { maximum: TITLE_MAX }
  validates :body,  presence: true, length: { maximum: BODY_MAX }
  validates :link_label, length: { maximum: LABEL_MAX }
  validates :status, inclusion: { in: STATUSES }
  validates :category, inclusion: { in: CATEGORIES }, if: -> { has_attribute?(:category) }
  validate  :link_url_is_safe
  validate  :goes_somewhere

  scope :recent_first, -> { order(Arel.sql("sent_at DESC NULLS LAST"), id: :desc) }

  # Contas que recebem o aviso
  def self.audience
    User.where(banned_at: nil).not_frozen
  end

  # Das contas que recebem, as que têm pelo menos um aparelho para push
  def self.push_audience
    web_push = PushSubscription.select(:user_id)
    audience.where(id: web_push)
            .or(audience.where.not(apns_token: [ nil, "" ]))
            .or(audience.where.not(fcm_token: [ nil, "" ]))
  end

  # Contas deste aviso: todas (sem segmento) ou só as do segmento
  def audience_scope
    scope = self.class.audience
    filters = (segment || {}).to_h.stringify_keys.slice(*SEGMENT_KEYS).compact_blank
    scope = scope.where(city: filters["city"]) if filters["city"]
    scope = scope.joins(:plan).where(plans: { name: filters["plan"] }) if filters["plan"]
    scope = scope.where(gender: GENDER_DB.fetch(filters["gender"], [ filters["gender"] ])) if filters["gender"]
    if filters["inactive_days"].to_i.positive?
      scope = scope.where("users.last_seen_at IS NULL OR users.last_seen_at < ?", filters["inactive_days"].to_i.days.ago)
    end
    scope = scope.where(id: UserConsent.granted_user_ids("marketing")) if marketing_only?
    scope
  end

  # Sem a coluna (migration não aplicada) todo aviso conta como promocional
  def promotional?
    !has_attribute?(:category) || category != "service"
  end

  # Promoção só para quem autorizou. Sem a tabela user_consents (migration não
  # aplicada em produção) não há como saber quem autorizou: segue como antes.
  def marketing_only?
    promotional? && UserConsent.available?
  end

  # Vai só para parte das contas (segmento ou autorização de promoções): a entrega e
  # a folha "Novidade" conferem pessoa a pessoa
  def targeted?
    segmented? || marketing_only?
  end

  def push_audience_scope
    self.class.push_audience.where(id: audience_scope.select(:id))
  end

  def segmented?
    (segment || {}).to_h.stringify_keys.slice(*SEGMENT_KEYS).compact_blank.any?
  end

  def scheduled?
    status == "scheduled"
  end

  # O aviso mais recente que esta pessoa ainda não viu (folha "Novidade" do layout)
  def self.pending_for(user)
    return nil unless user
    # Produção sem a migration (no Render as migrations não rodam sozinhas): o layout
    # chama isto em toda página — sem a tabela, simplesmente não há aviso
    return nil unless table_exists?

    since = [ user.created_at, SHOW_IN_APP_FOR.ago ].compact.max
    where(show_in_app: true).where.not(status: "scheduled")
      .where("sent_at >= ?", since)
      .where.not(id: AnnouncementView.where(user_id: user.id).select(:announcement_id))
      .order(sent_at: :desc).limit(10)
      .find { |announcement| !announcement.targeted? || announcement.audience_scope.exists?(user.id) }
  end

  def sending? = status == "sending"
  def sent?    = status == "sent"

  # Link de dentro do site (/plans) ou externo (https://...)
  def internal_link?
    link_url.to_s.start_with?("/") && !link_url.to_s.start_with?("//")
  end

  def button_label
    link_label.presence || "Ver novidade"
  end

  # Tocar no push abre o app: no link (se for do próprio site) ou no início — onde a
  # folha "Novidade" aparece de qualquer jeito
  def push_url
    internal_link? ? link_url : "/"
  end

  # Texto curto do push (as lojas cortam textos longos de qualquer jeito)
  def push_body
    body.squish.truncate(178)
  end

  # O que a folha "Novidade" precisa (layout e ActionCable usam o mesmo formato)
  def sheet_payload(preview: false)
    {
      kind:       "announcement",
      id:         (preview ? nil : id),
      title:      title,
      body:       body,
      link_url:   link_url.presence,
      link_label: (button_label if link_url.present?),
      external:   link_url.present? && !internal_link?
    }
  end

  def views_count
    views.count
  end

  # Último lote de push terminou (ou nem havia push): o aviso está enviado
  def finish_if_done!
    Announcement.where(id: id, status: "sending")
                .where("push_batches_done >= push_batches_total")
                .update_all(status: "sent", finished_at: Time.current, updated_at: Time.current)
    reload
  end

  private

  def normalize_fields
    self.title      = title.to_s.squish.presence
    self.body       = body.to_s.gsub("\r\n", "\n").strip.presence
    self.link_url   = link_url.to_s.strip.presence
    self.link_label = link_label.to_s.squish.presence
  end

  def link_url_is_safe
    return if link_url.blank?
    return if internal_link?

    uri = URI.parse(link_url)
    errors.add(:link_url, "deve começar com / (página do GeoMatch) ou https://") unless uri.is_a?(URI::HTTPS) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(:link_url, "não é um endereço válido")
  end

  def goes_somewhere
    errors.add(:base, "Escolha pelo menos um jeito de enviar: push ou aviso no app") unless send_push || show_in_app
  end
end
