class User < ApplicationRecord
  # Devise
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :omniauthable, omniauth_providers: %i[google_oauth2]


  # --- Aceite dos Termos e da Política (LGPD) ---
  # Só no cadastro pelo formulário (Users::RegistrationsController preenche
  # signup_consent_context, inclusive no cadastro iniciado pelo Google). Falha também
  # quando a caixa não vem no pedido (allow_nil: false). Seeds, testes e admin criam
  # contas sem esse contexto e não passam por aqui.
  attr_accessor :signup_consent_context, :marketing_opt_in

  validates :terms_of_use, acceptance: { accept: [ "1", "true", true ], allow_nil: false,
                                         message: 'devem ser aceitos para prosseguir.' },
                           on: :create, if: :signup_consent_context
  validates :data_policy, acceptance: { accept: [ "1", "true", true ], allow_nil: false,
                                        message: 'deve ser aceita para prosseguir.' },
                          on: :create, if: :signup_consent_context

  # Data de nascimento na 1ª etapa do cadastro (Conta), antes de criar a conta: sem ela,
  # ou com menos de 18 anos (birthdate_must_be_adult), a conta não é criada e nada é gravado
  validates :birthdate, presence: { message: "é obrigatória" }, on: :create, if: :signup_consent_context

  # Grava os aceites dentro da mesma transação que cria a conta
  after_create :record_signup_consents, if: :signup_consent_context

  has_many :user_consents # sem dependent: a prova do aceite fica após a exclusão

  # Link do e-mail que confirma a posse da conta na página pública /exclusao-de-conta
  # (AccountDeletionsController). Deixa de valer em 24h ou se o e-mail mudar.
  generates_token_for :account_deletion, expires_in: 24.hours do
    email
  end

  # --- Idade mínima: só maiores de 18 anos ---
  # Vale para qualquer caminho que grave a data (onboarding, Editar perfil, /users/edit,
  # APIs). Roda só quando a data muda: contas antigas com data faltando ou de menor não
  # quebram ao salvar outras coisas (plano, carteira…) — elas são listadas para revisão
  # manual em `bin/rails users:age_review`.
  MINIMUM_AGE   = 18
  MIN_BIRTHDATE = Date.new(1900, 1, 1)
  # Depois do onboarding a data só muda pelo suporte, que marca isto antes de salvar
  attr_accessor :birthdate_correction

  validate :birthdate_must_be_adult, if: :will_save_change_to_birthdate?
  validate :birthdate_locked_after_onboarding, on: :update, if: :will_save_change_to_birthdate?

  def self.adult_birthdate?(date, today: Date.current)
    return false if date.nil? || date > today || date < MIN_BIRTHDATE

    age = today.year - date.year
    age -= 1 if today < date + age.years
    age >= MINIMUM_AGE
  end

  # --- Associações ---
  belongs_to :plan
  validates :plan, presence: true

  has_many :payments, dependent: :destroy
  has_one  :latest_approved_payment,
           -> { where(state: 'approved').order(created_at: :desc) },
           class_name: 'Payment'
  has_many :likes, foreign_key: :liker_id, dependent: :destroy
  has_many :push_subscriptions, dependent: :destroy
  # Assinatura mensal no cartão (Mercado Pago). Ao apagar a conta, a cobrança precisa
  # ser cancelada no Mercado Pago antes (ver Users::RegistrationsController#destroy).
  has_many :subscriptions, dependent: :destroy
  before_destroy :cancel_card_subscriptions, prepend: true
  # Fotos seguradas pelo filtro (PhotoReview, item 11) não estão anexadas a nada: apaga os arquivos
  before_destroy :purge_held_photos
  
  # Matches
  has_many :matches_as_user, class_name: 'Match', foreign_key: 'user_id', dependent: :destroy
  has_many :matches_as_matched_user, class_name: 'Match', foreign_key: 'matched_user_id', dependent: :destroy
  
  has_many :notifications, foreign_key: :recipient_id, dependent: :destroy
  has_many :stories, dependent: :destroy
  has_many :blog_posts, dependent: :destroy

  has_many :favorites, dependent: :destroy
  # Perguntas do perfil ("Um encontro perfeito em Salvador é…") — ProfilePrompt
  has_many :profile_prompts, dependent: :delete_all
  has_many :favorited_users, through: :favorites, source: :favorited_user

  # Encerrar conta (Meu Perfil): o que OUTRAS pessoas têm apontando para esta conta
  # também sai — sem isto o DELETE /users quebrava na chave estrangeira (500) e a
  # conta não era apagada. Nenhum desses models tem callback de destroy.
  has_many :likes_received,         class_name: "Like",         foreign_key: :liked_id,          dependent: :delete_all
  has_many :favorited_by,           class_name: "Favorite",     foreign_key: :favorited_user_id, dependent: :delete_all
  has_many :notifications_as_actor, class_name: "Notification", foreign_key: :actor_id,          dependent: :delete_all
  has_many :reactions, dependent: :delete_all
  has_many :locations, dependent: :delete_all
  has_many :profiles,  dependent: :delete_all

  # =========================================================
  # BLOQUEIOS
  # =========================================================
  
  has_many :blocks_sent, class_name: 'Block', foreign_key: 'blocker_id', dependent: :destroy
  has_many :blocked_users, through: :blocks_sent, source: :blocked

  has_many :blocks_received, class_name: 'Block', foreign_key: 'blocked_id', dependent: :destroy
  has_many :blocked_by_users, through: :blocks_received, source: :blocker

  has_many :reports_sent, class_name: 'Report', foreign_key: :reporter_id, dependent: :destroy

  # Cupons resgatados por este usuário
  has_many :user_coupons, dependent: :destroy
  has_many :coupons, through: :user_coupons

  # =========================================================
  # MIMOS (carteira e presentes virtuais)
  # =========================================================
  has_one  :wallet, class_name: 'UserWallet', dependent: :destroy
  has_many :mimo_transactions_sent,     class_name: 'MimoTransaction', foreign_key: :sender_id,   dependent: :destroy
  # Quem recebeu encerrou a conta: o registro fica para quem enviou (o histórico
  # financeiro de uma pessoa não some com a exclusão da outra) — só sem o destinatário.
  # Quem ENVIOU Mimos pagos não encerra pelo app (AccountClosure): sender_id é NOT NULL.
  has_many :mimo_transactions_received, class_name: 'MimoTransaction', foreign_key: :receiver_id, dependent: :nullify
  has_many :withdrawal_requests, dependent: :destroy

  # Atributo virtual — coupon_code chega junto do form de onboarding/perfil,
  # mas não é coluna do banco. Sem isto, permitir :coupon_code em user_params
  # quebraria o update com ActiveModel::UnknownAttributeError.
  attr_accessor :coupon_code

  # Active Storage
  has_one_attached :avatar
  has_one_attached :avatar_original
  has_one_attached :document_front
  has_one_attached :document_back
  has_one_attached :selfie_with_document
  has_many_attached :album_photos
  # Ordem do álbum = ordem dos anexos por id (ver reorder_album_photos!). São os
  # mesmos dois has_many que o has_many_attached cria, só que com ORDER BY: sem
  # ele o Postgres devolve as fotos na ordem física ou do índice, não na escolhida.
  # O de blobs é refeito em seguida porque um :through precisa vir depois da
  # associação por onde passa.
  has_many :album_photos_attachments, -> { where(name: "album_photos").order(:id) },
           as: :record, class_name: "ActiveStorage::Attachment", inverse_of: :record, dependent: :destroy
  has_many :album_photos_blobs, through: :album_photos_attachments, class_name: "ActiveStorage::Blob", source: :blob

  # Editar Perfil tem 6 posições: a foto principal (avatar) + 5 no álbum
  ALBUM_PHOTOS_LIMIT = 5 # padrão; em vigor: User.album_photos_limit (Central: fotos no perfil − a principal)

  def self.album_photos_limit
    [ AppConfig.app(:max_photos).to_i - 1, 1 ].max
  end
  HOBBIES_LIMIT      = 8

  # Enum de escolaridade (coluna integer no banco)
  # (3+ vieram com "Mais sobre você" do Editar perfil — ProfileDetails::EDUCATION)
  enum :education_level, {
    high_school:          0,
    college_incomplete:   1,
    college_complete:     2,
    postgraduate:         3,
    masters_doctorate:    4,
    education_not_informed: 5
  }, validate: { allow_nil: true }

  # Geocoder — usa o campo :address, que é sincronizado a partir dos componentes
  geocoded_by :address
  before_validation :sync_address_from_components
  after_validation :geocode, if: ->(obj) { obj.address.present? && obj.will_save_change_to_address? }

  # =========================================================
  # OMNIAUTH — Google OAuth2
  # =========================================================

  # Chamado pelo callback controller para buscar usuário existente pelo par provider+uid.
  def self.from_omniauth(auth)
    find_by(provider: auth.provider, uid: auth.uid)
  end

  # Chamado pelo Devise::RegistrationsController#build_resource durante GET e POST
  # de /users/sign_up para mesclar dados do Google (armazenados na sessão) ao
  # resource sendo construído. Nunca sobrescreve o que o usuário já preencheu.
  def self.new_with_session(params, session)
    super.tap do |user|
      next unless (data = session["devise.google_data"])

      # A sessão vai para o cookie em JSON: as chaves voltam como texto, não símbolo
      data = data.to_h.with_indifferent_access

      user.email    = data[:email]    if user.email.blank?
      user.username = data[:name]     if user.username.blank?
      user.provider = data[:provider]
      user.uid      = data[:uid]
    end
  end

  # --- Scopes ---
  scope :expired_premium, -> { 
    free_plan = Plan.find_by(name: 'Free')
    return none unless free_plan
    where.not(plan_id: free_plan.id).where('premium_until < ?', Time.current) 
  }
  
  scope :filter_by_age, ->(min, max) {
    return all if min.blank? || max.blank?
    start_date = (max.to_i + 1).years.ago.to_date + 1.day
    end_date   = min.to_i.years.ago.to_date
    where(birthdate: start_date..end_date)
  }

  # Fora da descoberta: modo oculto e conta congelada
  scope :visible,       -> { where(invisible: [false, nil]).not_frozen }
  scope :not_frozen,    -> { account_freezing? ? where(frozen_at: nil) : all }
  # "Explorar cidades": tira quem ligou o olho daquela tela (só dela — o mapa usa :visible)
  scope :findable_in_city_search, -> { city_search_hiding? ? where(hidden_from_city_search: false) : all }
  # Filtra utilizadores ativos no mapa: só aparecem quem atualizou a localização
  # nos últimos 5 minutos. O heartbeat (presence.js) bate a cada 60s; o threshold
  # de 5 min tolera bloqueios breves de ecrã e quedas de rede temporárias.
  # Quem fechar o app sem fazer logout desaparece ao fim de 5 min de inatividade.
  scope :online_on_map, -> { where('last_location_updated_at >= ?', 5.minutes.ago) }
  # "Localização em tempo real": só quem autorizou aparece no mapa (LGPD).
  # nil = ainda não respondeu à tela de autorização = não compartilha.
  scope :sharing_location, -> { where(share_location: true) }

  # Desligar a localização (por qualquer caminho) apaga a última posição guardada
  before_save :forget_location_when_sharing_off
  before_save :stamp_location_update
  
  # --- Callbacks ---
  after_create :attach_default_avatar
  before_validation :set_default_plan, on: :create

  # --- Métodos Públicos ---

  # =========================================================
  # REGRAS DOS PLANOS (ATUALIZADO)
  # =========================================================

  # 1. Pode usar o MODO INVISÍVEL?
  # Regra: Só Gold pode (ou se o JSON permitir explicitamente)
  def can_use_invisible_mode?
    features = (plan.features || {}).with_indifferent_access
    return true if features[:allow_invisible] == true
    
    plan.name == 'Gold'
  end

  # =========================================================
  # LÓGICA DE LIMITES (CORRIGIDA E BLINDADA)
  # =========================================================

  # 1. Verifica se pode dar LIKE
  def can_like?
    # O truque está aqui: .with_indifferent_access
    features = (plan.features || {}).with_indifferent_access

    # 1. Se for ilimitado (Plus ou Gold)
    return true if features[:likes_right_unlimited] == true

    # 2. Se tiver limite numérico (Free: 47)
    limit = features[:likes_right_limit]
    
    if limit.present?
      # Regra de Reset: 5 horas
      if last_like_reset_at.nil? || Time.current > (last_like_reset_at + 5.hours)
        reset_likes_counter!
      end
      
      # Verifica saldo atual
      return likes_count < limit.to_i
    end

    # FAILSAFE: Se o usuário é FREE e não achou limite, BLOQUEIA por padrão 47
    if plan.name == 'Free'
      return likes_count < 47
    end

    true
  end

  # 2. Incrementa o contador de LIKE
  def increment_likes!
    features = (plan.features || {}).with_indifferent_access
    
    unless features[:likes_right_unlimited] == true
      update(last_like_reset_at: Time.current) if likes_count == 0
      increment!(:likes_count)
    end
  end

  # 3. Verifica se pode enviar MENSAGEM
  def can_send_message?
    features = (plan.features || {}).with_indifferent_access
    dm_config = (features[:direct_messages] || {}).with_indifferent_access

    # --- REGRA 1: Plus e Gold são ILIMITADOS ---
    return true if ['Plus', 'Gold'].include?(plan.name)

    # --- REGRA 2: Créditos avulsos desbloqueiam envio para qualquer plano ---
    return true if one_off_message_credits > 0

    # --- REGRA 3: Free tem limite diário de 3 ---
    if plan.name == 'Free'
      limit = AppConfig.app(:free_messages_per_day).to_i # Central de administração (padrão 3)

      if last_message_reset_at.nil? || Time.current > (last_message_reset_at + 24.hours)
        reset_messages_counter!
      end

      return messages_count < limit
    end

    # Fallback: usa o JSON do banco
    return false if dm_config[:enabled] == false
    return true if features[:unlimited_messages] == true || dm_config[:daily_limit].nil?

    limit = dm_config[:daily_limit]
    if limit.present?
      if last_message_reset_at.nil? || Time.current > (last_message_reset_at + 24.hours)
        reset_messages_counter!
      end
      return messages_count < limit.to_i
    end

    true
  end

  # 4. Incrementa o contador de MENSAGEM (consome crédito avulso se houver)
  def increment_messages!
    features = (plan.features || {}).with_indifferent_access
    is_unlimited = ['Plus', 'Gold'].include?(plan.name) || features[:unlimited_messages] == true

    return if is_unlimited

    # Prioridade: consome crédito avulso antes do limite diário do plano
    if one_off_message_credits > 0
      use_message_credit!
    else
      update(last_message_reset_at: Time.current) if messages_count == 0
      increment!(:messages_count)
    end
  end

  # 5. Adiciona 1 crédito de mensagem avulsa (chamado após pagamento aprovado)
  def add_message_credit!
    increment!(:one_off_message_credits)
  end

  # 6. Consome 1 crédito de mensagem avulsa (só decrementa se houver saldo)
  def use_message_credit!
    return false unless one_off_message_credits > 0

    decrement!(:one_off_message_credits)
    true
  end

  # =========================================================

  def downgrade_to_free!
    free_plan = Plan.find_by(name: 'Free')
    return unless free_plan
    transaction do
      update!(plan: free_plan, premium_until: nil)
    end
  end

  def has_real_avatar?
    avatar.attached? && avatar.blob.filename.to_s != "avatarfoto.jpg"
  end

  def avatar_or_default
    if has_real_avatar?
      avatar
    elsif (first = album_photos.first)
      first
    else
      "avatarfoto.jpg"
    end
  end

  def avatar_url
    helpers = Rails.application.routes.url_helpers
    if has_real_avatar?
      helpers.url_for(avatar)
    elsif (first_album = album_photos.first)
      helpers.url_for(first_album)
    else
      ActionController::Base.helpers.asset_path("avatarfoto.jpg")
    end
  end

  def matches
    Match.where("user_id = ? OR matched_user_id = ?", id, id)
  end

  def excluded_user_ids
    blocked_users.pluck(:id) + blocked_by_users.pluck(:id)
  end

  def display_name
    if username.present?
      parts = username.split
      parts.size > 1 ? "#{parts.first} #{parts.last}" : parts.first
    else
      email&.split('@')&.first || "Usuário"
    end
  end

  # Só o primeiro nome — o que outros usuários veem no mapa, nos stories e nas
  # prévias (LGPD: minimização). Nunca cai para o e-mail, ao contrário de display_name.
  def first_name
    username.to_s.split.first.presence || "Usuário"
  end

  # --- Aceites e autorizações (UserConsent) ---

  # Grava um aceite/autorização. context: { ip:, user_agent:, source: }
  def record_consent!(kind, granted:, context: {}, version: LegalDocuments.version_for(kind))
    UserConsent.create!(
      user_id: id, kind: kind.to_s, granted: granted, version: version,
      ip: context[:ip], user_agent: context[:user_agent].to_s.first(500).presence,
      source: context[:source]
    )
  end

  def latest_consents
    return {} unless UserConsent.available?

    UserConsent.latest_for(id)
  end

  def consent_granted?(kind)
    latest_consents[kind.to_s]&.granted == true
  end

  # Aceitou a versão atual dos Termos e da Política? Sem a tabela (migration não
  # aplicada) não há como saber — não bloqueia ninguém.
  def accepted_current_legal_terms?
    return true unless UserConsent.available?

    latest = latest_consents
    UserConsent::REQUIRED_KINDS.all? do |kind|
      row = latest[kind]
      row&.granted && row.version == LegalDocuments.version_for(kind)
    end
  end

  # --- "Quem quero conhecer" (interested_in) — pode revelar orientação sexual ---
  # Usado nas sugestões só com autorização (UserConsent "interested_in"); enviado a
  # outros usuários só com "Mostrar no meu perfil" (show_interested_in) ligado.
  INTERESTED_IN_NOT_INFORMED = "nao_informar".freeze # valor do formulário; grava nil
  INTERESTED_IN_CONSENT_ERROR =
    "Para usar \"Quem quero conhecer\" nas sugestões, marque a autorização ou escolha \"Prefiro não informar\"".freeze

  def self.show_interested_in_column?
    column_names.include?("show_interested_in")
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # O que outros usuários podem ver (mapa, broadcast, perfil, APIs)
  def public_interested_in
    return nil unless has_attribute?(:show_interested_in) && show_interested_in

    interested_in.presence
  end

  # Aplica a escolha do onboarding/Editar perfil. Devolve a mensagem de erro (ou nil).
  # Depois do save, chame record_interested_in_consent!(context).
  def assign_interested_in_choice(value, consent:, show:)
    value = value.to_s.strip
    @pending_interested_in_consent = nil

    if value.blank? || value == INTERESTED_IN_NOT_INFORMED
      self.interested_in = nil
      self.show_interested_in = false if has_attribute?(:show_interested_in)
      return nil
    end

    consent = ActiveModel::Type::Boolean.new.cast(consent) || false
    # Valor salvo antes da autorização existir e não mudado agora: não trava o resto do
    # perfil (fica escondido dos outros — public_interested_in)
    unchanged = interested_in_in_database.present? && value == interested_in_in_database
    return INTERESTED_IN_CONSENT_ERROR unless consent || unchanged || consent_granted?("interested_in")

    @pending_interested_in_consent = true if consent && !consent_granted?("interested_in")
    self.interested_in = value
    self.show_interested_in = (ActiveModel::Type::Boolean.new.cast(show) || false) if has_attribute?(:show_interested_in)
    nil
  end

  def record_interested_in_consent!(context)
    return unless @pending_interested_in_consent && UserConsent.available?

    record_consent!("interested_in", granted: true, context: context, version: nil)
    @pending_interested_in_consent = nil
  end

  # Retirar a autorização apaga o valor (e o "Mostrar no meu perfil")
  def forget_interested_in!
    attrs = { interested_in: nil }
    attrs[:show_interested_in] = false if has_attribute?(:show_interested_in)
    update_columns(attrs)
  end

  # Aceite dos Termos e da Política (e a escolha de promoções) numa vez só
  def accept_legal_terms!(context:, marketing: nil)
    transaction do
      record_consent!("terms", granted: true, context: context)
      record_consent!("privacy", granted: true, context: context)
      record_consent!("marketing", granted: marketing, context: context, version: nil) unless marketing.nil?
    end
  end

  def birthdate_must_be_adult
    return if birthdate.nil? # obrigatoriedade fica no onboarding; aqui só o valor

    if birthdate > Date.current
      errors.add(:birthdate, :future, message: "não pode ser no futuro")
    elsif birthdate < MIN_BIRTHDATE
      errors.add(:birthdate, :too_old, message: "não é válida")
    elsif !User.adult_birthdate?(birthdate)
      errors.add(:birthdate, :underage, message: "mostra menos de 18 anos. O GeoMatch é só para maiores de 18 anos")
    end
  end
  private :birthdate_must_be_adult

  # Preencher uma data que faltava pode; trocar a já informada, só o suporte
  def birthdate_locked_after_onboarding
    return if birthdate_correction
    return unless onboarding_completed_in_database
    return if birthdate_in_database.nil?

    errors.add(:birthdate, :locked, message: "não pode ser alterada. Para corrigir, fale com o suporte")
  end
  private :birthdate_locked_after_onboarding

  def age
    return nil unless birthdate
    today = Date.current
    age_calc = today.year - birthdate.year
    age_calc -= 1 if today < birthdate + age_calc.years
    age_calc
  end

  def hobbies_list
    (hobbies || "").split(",")
  end

  def hobbies_list=(values)
    val_to_save = values.is_a?(String) ? values.split(',') : values
    self.hobbies = val_to_save.map(&:strip).reject(&:blank?).uniq(&:downcase).first(HOBBIES_LIMIT).join(",")
  end

  # Reordena o álbum (fotos 2 a 6 de Editar Perfil). A ordem é a dos ids dos
  # anexos, então reordenar = trocar os blobs entre os anexos que já existem.
  # Ids de fora do álbum são ignorados; fotos não citadas vão para o fim.
  def reorder_album_photos!(attachment_ids)
    blob_by_attachment = album_photos_attachments.pluck(:id, :blob_id).to_h
    slots     = blob_by_attachment.keys
    requested = attachment_ids.map(&:to_i).uniq & slots
    new_order = requested + (slots - requested)
    return if new_order == slots

    transaction do
      # Nome provisório: o índice único (record, name, blob) não deixa dois anexos
      # do álbum apontarem para o mesmo blob no meio da troca.
      ActiveStorage::Attachment.where(id: slots).update_all(name: "album_photos_reordering")
      slots.zip(new_order).each do |slot_id, source_id|
        ActiveStorage::Attachment.where(id: slot_id)
                                 .update_all(name: "album_photos", blob_id: blob_by_attachment[source_id])
      end
    end
    album_photos_attachments.reset
  end

  # Itens que contam para a barra "X% completo" em /meu-perfil. Todos com o
  # mesmo peso e todos preenchíveis pelo próprio usuário (tela de editar perfil
  # ou verificação de identidade).
  def profile_completion_checks
    {
      avatar:        has_real_avatar?,
      username:      username.present?,
      bio:           bio.present?,
      birthdate:     birthdate.present?,
      gender:        gender.present?,
      interested_in: interested_in.present?,
      city:          city.present?,
      hobbies:       hobbies_list.any?(&:present?),
      album_photos:  album_photos.attached?,
      verified:      verified?
    }
  end

  def profile_completion_percentage
    checks = profile_completion_checks
    ((checks.count { |_, done| done } * 100.0) / checks.size).round
  end

  # =========================================================
  # MAIS SOBRE VOCÊ / ESTILO DE VIDA / LUGARES (Editar perfil — ProfileDetails)
  # =========================================================

  # Até as colunas existirem no banco (migration AddProfileDetailsToUsers) as seções
  # ficam escondidas em vez de quebrar a página
  def self.profile_details?
    (ProfileDetails::COLUMNS - column_names).empty?
  end

  before_validation :normalize_profile_details, if: -> { User.profile_details? }
  validate :profile_details_choices, if: -> { User.profile_details? }

  def profile_detail(name)
    has_attribute?(name) ? self[name] : nil
  end

  # Em produção a coluna é criada à mão (migrations desligadas); até lá o olho de
  # "Explorar cidades" fica indisponível em vez de quebrar a galeria
  def self.city_search_hiding?
    column_names.include?("hidden_from_city_search")
  end

  def hidden_from_city_search?
    has_attribute?(:hidden_from_city_search) && self[:hidden_from_city_search]
  end

  # =========================================================
  # PRIVACIDADE NO MAPA (tela /privacidade — "Em resumo")
  # =========================================================

  # "Só quem está perto te vê": raio máximo do mapa, também no servidor
  MAP_RADIUS_KM = 0.3
  # "Sua posição nunca é exata": o mapa recebe o centro de uma quadrícula de ~100 m
  # (fixa para cada pessoa) mais um desvio de até 35 m que muda a cada 5 minutos.
  # Assim, nem a média de várias leituras chega ao ponto exato — só à quadrícula.
  MAP_GRID_M        = 100.0
  MAP_JITTER_M      = 35.0
  MAP_JITTER_WINDOW = 5.minutes
  METERS_PER_DEGREE = 111_320.0

  def sharing_location?
    share_location == true
  end

  # Liga/desliga a localização passando pelo before_save (desligar apaga a posição).
  # Sem validações: contas antigas com algum dado fora do padrão não travam aqui.
  def set_share_location!(value)
    self.share_location = value
    save!(validate: false)
  end

  # Cadastro pelo Google (provider/uid vindos da sessão): sem senha. Dá para criar uma
  # depois em "Esqueci a senha"; até lá, entra pelo Google.
  def password_required?
    return false if new_record? && provider.present? && uid.present? && password.blank?

    super
  end

  # Segundo plano ainda não perguntado (nem autorizado nem recusado): o mapa do app
  # nativo pergunta à parte, depois da etapa Mapa do cadastro
  def background_location_undecided?
    return false unless UserConsent.available?

    # "location_off" (registrado até 26/12/2026): desligar a localização em Privacidade
    # gravava a retirada sozinho — não foi uma recusa do segundo plano.
    row = latest_consents["background_location"]
    row.nil? || (!row.granted && row.source == "location_off")
  end

  # Conta antiga com "Quem quero conhecer" salvo antes da autorização existir: no
  # próximo acesso, a tela de aceite pergunta (ConsentsController)
  def interested_in_consent_pending?
    return false unless UserConsent.available? && interested_in.present?

    !latest_consents.key?("interested_in")
  end

  # Estado da autorização de localização (tela do mapa, live_location.js):
  #   "undecided"  — ainda não respondeu (share_location nil)
  #   "off"        — "Agora não" ou desligou em Privacidade
  #   "foreground" — só com o app aberto
  #   "background" — também em segundo plano (exige UserConsent "background_location")
  def location_consent_state
    return "undecided" if share_location.nil?
    return "off" unless share_location

    consent_granted?("background_location") ? "background" : "foreground"
  end

  # Fora do mapa dos outros: modo oculto, localização desligada ou conta congelada
  def hidden_from_map?
    invisible? || !sharing_location? || account_frozen?
  end

  # [lat, lng] que os outros recebem no mapa — nunca a coordenada do GPS
  def approximate_coordinates(at = Time.current)
    return nil if latitude.blank? || longitude.blank?

    lat = latitude.to_f
    lng = longitude.to_f
    grid_lat = MAP_GRID_M / METERS_PER_DEGREE
    grid_lng = MAP_GRID_M / (METERS_PER_DEGREE * Math.cos(lat * Math::PI / 180))

    # Quadrícula deslocada por pessoa (quem está no mesmo quarteirão não empilha)
    offset_a, offset_b = map_privacy_randoms("grid")
    center_lat = ((lat / grid_lat) - offset_a).floor * grid_lat + (offset_a + 0.5) * grid_lat
    center_lng = ((lng / grid_lng) - offset_b).floor * grid_lng + (offset_b + 0.5) * grid_lng

    angle_r, distance_r = map_privacy_randoms("jitter:#{at.to_i / MAP_JITTER_WINDOW.to_i}")
    angle    = angle_r * 2 * Math::PI
    distance = Math.sqrt(distance_r) * MAP_JITTER_M
    jitter_lat = distance * Math.sin(angle) / METERS_PER_DEGREE
    jitter_lng = distance * Math.cos(angle) / (METERS_PER_DEGREE * Math.cos(center_lat * Math::PI / 180))

    [ (center_lat + jitter_lat).round(6), (center_lng + jitter_lng).round(6) ]
  end

  # =========================================================
  # ESCONDER MINHA IDADE (Gold)
  # =========================================================

  # Em produção a coluna é criada à mão (migrations desligadas); até lá o
  # interruptor fica indisponível e as idades continuam aparecendo
  # =========================================================
  # CONGELAR CONTA (folha "Encerrar conta" em Meu Perfil)
  # Ninguém vê o perfil (descoberta, mapa, página de perfil); fotos, conversas,
  # curtidas e favoritos ficam guardados. Só descongela pelos botões das telas
  # "Até breve!" e "Que bom que você voltou" (UsersController#unfreeze_account) —
  # entrar de novo leva à segunda, não descongela sozinho.
  # =========================================================

  def self.account_freezing?
    column_names.include?("frozen_at")
  end

  # "frozen?" é do Ruby (Object#frozen?) — por isso account_frozen?
  def account_frozen?
    has_attribute?(:frozen_at) && self[:frozen_at].present?
  end

  # Congela e tira do mapa: sem coordenadas, ninguém reabre o mapa e encontra a pessoa
  def freeze_account!
    update_columns(frozen_at: Time.current, latitude: nil, longitude: nil, last_location_updated_at: nil)
  end

  def unfreeze_account!
    update_column(:frozen_at, nil) if account_frozen?
  end

  def self.age_hiding?
    column_names.include?("hide_age")
  end

  def can_hide_age?
    plan.present? && plan.allows_hide_age?
  end

  # Só vale enquanto o plano permitir: se o Gold vencer, a idade volta a aparecer
  def age_hidden?
    has_attribute?(:hide_age) && self[:hide_age] == true && can_hide_age?
  end

  # "Não ver anúncios" (Gold) — coluna hide_ads: vazia = ligado (todo Gold começa sem
  # anúncios), false = a pessoa desligou. Sem a coluna no banco, o Gold fica sem anúncios.
  def self.ads_hiding?
    column_names.include?("hide_ads")
  end

  def can_hide_ads?
    plan.present? && plan.allows_hide_ads?
  end

  # Só vale enquanto o plano permitir: se o Gold vencer, os anúncios voltam
  def ads_hidden?
    return false unless can_hide_ads?

    !has_attribute?(:hide_ads) || self[:hide_ads] != false
  end

  # Idade que os OUTROS veem (cartões, perfil, mapa, notificações)
  def public_age
    age_hidden? ? nil : age
  end

  # "Online agora": usou o app há pouco (o filtro "Online agora" da tela de início usa o mesmo)
  ONLINE_WINDOW = 2.minutes

  def online?
    last_seen_at.present? && last_seen_at > ONLINE_WINDOW.ago
  end

  def premium?
    premium_until.present? && premium_until > Time.current
  end

  def banned?
    banned_at.present?
  end

  # Conta banida com saldo (item 10 do documento do painel; Termos: aviso e 48 horas
  # para retirar o saldo). Nesse prazo a pessoa entra só para sacar
  # (ApplicationController#restrict_banned_account!). Depois o login fecha e o saldo
  # continua guardado na carteira — sai pelo suporte. Nada é zerado aqui.
  BAN_WITHDRAW_WINDOW = 48.hours
  BAN_REASONS = [ "Assédio ou ofensa", "Perfil falso", "Golpe", "Conteúdo impróprio", "Menor de idade" ].freeze

  def ban!
    update!(banned_at: Time.current)
    cancel_card_subscriptions(by: "banned")
    leave_map_after_ban!
  end

  def unban!
    update!(banned_at: nil)
  end

  def purge_held_photos
    return unless PhotoReview.available?

    PhotoReview.where(user_id: id).where.not(blob_id: nil).find_each do |review|
      review.blob&.purge_later unless review.attached_anywhere?
    end
  rescue StandardError => e
    Rails.logger.error "[User#purge_held_photos] user=#{id}: #{e.class}: #{e.message}"
  end

  def ban_withdraw_deadline
    banned_at && banned_at + BAN_WITHDRAW_WINDOW
  end

  def ban_balance_cents
    wallet&.balance_cents.to_i
  end

  # Dentro das 48 horas e com dinheiro na carteira
  def ban_withdraw_window?
    banned? && ban_withdraw_deadline > Time.current && ban_balance_cents.positive?
  end

  # O motivo fica na Auditoria (admin_logs, ação ban_user), escolhido por quem baniu
  def ban_reason
    return nil unless banned?

    AdminLog.where(action: "ban_user", target_type: "User", target_id: id)
            .where("created_at >= ?", banned_at - 1.minute)
            .order(created_at: :desc).pick(Arel.sql("details->>'reason'"))
  end

  # Impede login via Devise se o usuário estiver banido — menos nas 48 horas para
  # sacar o saldo (item 10)
  def active_for_authentication?
    super && (!banned? || ban_withdraw_window?)
  end

  def inactive_message
    banned? ? :banned : super
  end

  private def leave_map_after_ban!
    update_columns(latitude: nil, longitude: nil, last_location_updated_at: nil)
    ActionCable.server.broadcast("map_updates", { action: "leave", user_id: id })
  rescue StandardError => e
    Rails.logger.warn "[User#ban!] não tirou do mapa: #{e.class}: #{e.message}"
  end

  # =========================================================
  # PERMISSÕES DE VISUALIZAÇÃO (NOTIFICAÇÕES)
  # =========================================================

  # Verifica genericamente uma feature: premium (via cupom/pagamento) libera tudo,
  # senão consulta o JSON de features do plano.
  def has_feature?(feature_name)
    return true if premium?
    features = (plan.features || {}).with_indifferent_access
    features[feature_name] == true
  end

  # 1. Pode ver quem curtiu ELE? (Aba "Quem te curtiu")
  # Free: Não | Plus: Sim | Gold: Sim | Premium (cupom): Sim
  def can_see_who_liked_me?
    return true if premium?
    features = (plan.features || {}).with_indifferent_access
    features[:see_who_liked_me] == true
  end

  # ---------- Ois recebidos (Conexões › "Te deram oi") ----------
  # Quem te deu um oi que ainda vale (Like.active — 24 horas). Saem: oi vencido, quem já
  # se conectou com você (vai para Mensagens), quem você pulou (Like is_like: false),
  # bloqueios nos dois sentidos e contas banidas. Mimo não é oi. A lista, o número do
  # menu e o aviso em tempo real usam esta mesma regra — por isso sempre batem.
  def received_like_notifications
    discarded  = Like.rejections.where(liker_id: id).select(:liked_id)
    # notifications.notifiable_id é texto (polimórfico com UUIDs): compara como texto
    active_ois = Like.active.where(liked_id: id).select(Arel.sql("CAST(likes.id AS varchar)"))
    notifications.where(notifiable_type: "Like", notifiable_id: active_ois)
                 .where.not(actor_id: excluded_user_ids)
                 .where.not(actor_id: discarded)
                 .where.not(actor_id: connected_user_ids_query)
                 .joins(:actor).merge(User.where(banned_at: nil))
  end

  # Ois que eu dei e ainda valem, sem conexão (Conexões › "Ois enviados")
  def active_sent_ois
    likes.active
         .where.not(liked_id: excluded_user_ids)
         .where.not(liked_id: connected_user_ids_query)
         .joins(:liked).merge(User.where(banned_at: nil))
  end

  # Com quem já existe conexão (Match — pelos dois ois ou pela "Mensagem" do perfil)
  def connected_user_ids_query
    Match.for_user(id).select(Arel.sql("CASE WHEN matches.user_id = #{id.to_i} THEN matches.matched_user_id ELSE matches.user_id END"))
  end

  # Quem não aparece no Início: quem eu pulei, a quem dei um oi que ainda vale, com quem
  # já tenho conexão, bloqueios. Oi vencido sem conexão deixa o perfil voltar.
  def discovery_ignored_ids
    likes.rejections.pluck(:liked_id) +
      likes.active.pluck(:liked_id) +
      Match.for_user(id).pluck(:user_id, :matched_user_id).flatten.uniq.without(id) +
      excluded_user_ids
  end

  # Pessoas novas (ainda não vistas) em "Te deram oi" — uma por pessoa, como na lista
  def unseen_likes_count
    received_like_notifications.where(read_at: nil).distinct.count(:actor_id)
  end

  # Responder as perguntas do perfil de outras pessoas (a resposta vira mensagem): só Gold.
  # Quem não é Gold vê o aviso "Responda perguntas com o Gold" (users/_prompt_gold_modal).
  def can_reply_prompts?
    return false unless plan
    features = (plan.features || {}).with_indifferent_access
    plan.code.to_s == "gold" || plan.name.to_s == "Gold" || features[:reply_prompts] == true
  end

  # 2. Pode ver quem ELE curtiu? (Aba "Você curtiu")
  # Free: Não | Plus: Sim | Gold: Sim | Premium (cupom): Sim
  def can_see_who_i_liked?
    return true if premium?
    features = (plan.features || {}).with_indifferent_access
    features[:see_who_i_liked] == true
  end

  # Free: Não | Plus: Não | Gold: Sim | Premium (cupom): Sim
  def can_rewind?
    return true if premium?
    features = (plan.features || {}).with_indifferent_access
    features[:rewind_profile] == true
  end

  # Free: Não | Plus: Não | Gold: Sim | Premium (cupom): Sim
  def can_search_by_distance?
    return true if premium?
    features = (plan.features || {}).with_indifferent_access
    features[:search_by_distance] == true
  end

  # =========================================================
  # CUPONS
  # =========================================================

  # Aplica um cupom ao usuário, concedendo dias de acesso premium.
  # Retorna { success: Boolean, message: String }.
  def apply_coupon(coupon_code)
    coupon = Coupon.active.find_by(code: coupon_code.to_s.strip.upcase)

    return { success: false, message: "Cupom inválido ou expirado." } unless coupon
    return { success: false, message: "Você já usou este cupom." } if user_coupons.exists?(coupon: coupon)
    return { success: false, message: "Limite de usos para este cupom atingido." } unless coupon.available?

    case coupon.discount_type
    when 'free_access'
      # Concede acesso premium por `duration_days`, estendendo a partir do maior
      # entre o premium atual (se ainda válido) e o momento presente.
      current_premium_until = premium_until || Time.current
      new_premium_until     = [current_premium_until, Time.current].max + coupon.duration_days.days

      transaction do
        update!(premium_until: new_premium_until)
        coupon.increment_usage!
        user_coupons.create!(coupon: coupon, applied_at: Time.current)
      end

      { success: true, message: "Cupom aplicado com sucesso! Você ganhou #{coupon.duration_days} dias de acesso premium." }
    else
      { success: false, message: "Tipo de cupom não suportado." }
    end
  rescue => e
    Rails.logger.error "Erro ao aplicar cupom #{coupon_code} para User##{id}: #{e.message}"
    { success: false, message: "Ocorreu um erro ao aplicar o cupom. Tente novamente." }
  end

  # Conta apagada ou banida: a assinatura no cartão (Mercado Pago) não pode continuar
  # cobrando. Falha no Mercado Pago não impede apagar a conta — fica no log, e se uma
  # cobrança dessa assinatura chegar depois, o webhook cancela (SubscriptionService).
  # Conta encerrada ou banida: cancela no Mercado Pago as assinaturas de cartão. O que
  # falhar vai para o CancelPreapprovalJob (tenta de novo e alerta o suporte se desistir) —
  # os ids são lidos antes, porque na exclusão as linhas somem junto com o usuário.
  def cancel_card_subscriptions(by: "account_deleted")
    open_ids = subscriptions.open.where.not(mp_preapproval_id: [ nil, "" ]).pluck(:mp_preapproval_id)
    return if open_ids.empty? && !subscriptions.open.exists?

    failed_ids =
      begin
        MercadoPago::SubscriptionService.new.cancel_all!(self, by: by).map(&:mp_preapproval_id)
      rescue StandardError => e
        Rails.logger.error "[Subscription] User##{id}: #{e.class}: #{e.message}"
        open_ids
      end

    failed_ids.compact_blank.uniq.each do |preapproval_id|
      CancelPreapprovalJob.perform_later(preapproval_id, id, by)
    end
  rescue StandardError => e
    Rails.logger.error "[Subscription] User##{id}: #{e.class}: #{e.message}"
  end

  private

  # Toda posição nova (mapa, app nativo, API) marca a hora: é o que diz se a posição é
  # "de agora" (ConnectionPlace.fresh_position?, busca por distância). O login não mexe
  # mais nesse campo — antes ele marcava a hora sem posição nova.
  def stamp_location_update
    return unless has_attribute?(:last_location_updated_at)
    return unless will_save_change_to_latitude? || will_save_change_to_longitude?
    return if latitude.blank? || longitude.blank?
    return if will_save_change_to_last_location_updated_at?

    self.last_location_updated_at = Time.current
  end

  def forget_location_when_sharing_off
    return unless will_save_change_to_share_location? && share_location == false

    self.latitude = nil
    self.longitude = nil
    self.last_location_updated_at = nil if has_attribute?(:last_location_updated_at)
  end

  # Cadastro pelo formulário: prova do aceite dos Termos, da Política e da escolha de
  # promoções. Roda no after_create — se falhar, a conta também não é criada. Sem a
  # tabela (migration não aplicada em produção) o cadastro segue como antes.
  def record_signup_consents
    return unless UserConsent.available?

    # Promoções ficam na 2ª etapa (Perfil): sem a caixa no pedido, nada é gravado aqui
    marketing = marketing_opt_in.nil? ? nil : (ActiveModel::Type::Boolean.new.cast(marketing_opt_in) || false)
    accept_legal_terms!(context: signup_consent_context, marketing: marketing)
  end

  # Listas: sem vazios e repetidos, só opções conhecidas; "Prefiro não informar" vale sozinho
  def normalize_profile_details
    ProfileDetails::MULTI_CHOICES.each do |field, options|
      values = Array(self[field]).map { |v| v.to_s.strip }.compact_blank.uniq
      values = if values.include?(ProfileDetails::NOT_INFORMED)
        [ ProfileDetails::NOT_INFORMED ]
      else
        values.select { |v| options.include?(v) }
      end
      limit = ProfileDetails::MULTI_LIMITS[field]
      self[field] = limit ? values.first(limit) : values
    end
    ProfileDetails::SINGLE_CHOICES.each_key { |field| self[field] = self[field].presence }
    self.occupation = occupation.to_s.squish.presence&.first(ProfileDetails::OCCUPATION_MAX)
  end

  def profile_details_choices
    ProfileDetails::SINGLE_CHOICES.each do |field, options|
      value = self[field]
      next if value.blank? || value == ProfileDetails::NOT_INFORMED || options.include?(value)

      errors.add(field, "não é uma opção válida")
    end
    cm = height_cm
    errors.add(:height_cm, "não é uma altura válida") if cm.present? && !(cm.zero? || ProfileDetails::HEIGHTS.include?(cm))
  end

  # Monta o campo :address a partir dos componentes para o geocoder funcionar
  def sync_address_from_components
    parts = [street, neighborhood, city, state].compact_blank
    self.address = parts.join(", ") if parts.any?
  end

  def reset_likes_counter!
    update(likes_count: 0, last_like_reset_at: Time.current)
  end

  def reset_messages_counter!
    update(messages_count: 0, last_message_reset_at: Time.current)
  end

  def attach_default_avatar
    return if avatar.attached?
    default_path = Rails.root.join("app/assets/images/avatarfoto.jpg")

    if File.exist?(default_path)
      avatar.attach(io: File.open(default_path), filename: "avatarfoto.jpg", content_type: "image/jpeg")
    else
      Rails.logger.error "⚠️ ERRO: avatarfoto.jpg não encontrado em app/assets/images"
    end
  end

  def set_default_plan
    self.plan ||= Plan.find_by(name: "Free") 
  end

  # Dois números em [0, 1) fixos para esta pessoa e este rótulo (HMAC com a
  # secret_key_base: de fora ninguém refaz o sorteio) — ver approximate_coordinates
  def map_privacy_randoms(label)
    digest = OpenSSL::HMAC.digest("SHA256", Rails.application.secret_key_base, "map-privacy:#{id}:#{label}")
    digest.unpack("NN").map { |n| n / 4_294_967_296.0 }
  end
end