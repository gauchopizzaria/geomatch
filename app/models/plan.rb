class Plan < ApplicationRecord
  monetize :price_cents

  has_many :payments, dependent: :nullify
  has_many :users, dependent: :nullify

  before_validation :set_defaults

  validates :code, presence: true, uniqueness: true
  validates :name, presence: true
  validates :price_cents, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :price_currency, presence: true
  validates :duration_days, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validates :duration_months, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validates :max_likes_per_day, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # Scopes para facilitar consultas
  scope :active, -> { where(active: true) }
  scope :inactive, -> { where(active: false) }
  scope :recommended, -> { where(is_recommended: true) }

  private

  def set_defaults
    self.has_boost      = false if has_boost.nil?
    self.has_incognito  = false if has_incognito.nil?
    self.active         = true  if active.nil?
    self.is_recommended = false if is_recommended.nil?
    self.max_likes_per_day ||= 50
    self.price_currency ||= 'BRL'
  end

  public

  # "Esconder minha idade": vale a chave hide_age de features quando existir;
  # sem ela, segue o modo oculto (allow_invisible) — ou seja, o Gold
  def allows_hide_age?
    flags = (features || {}).with_indifferent_access
    return flags[:hide_age] == true if flags.key?(:hide_age)

    flags[:allow_invisible] == true || code == "gold"
  end

  # "Não ver anúncios": vale a chave hide_ads de features quando existir (Central);
  # sem ela, segue o Gold (allow_invisible ou código gold), como o allows_hide_age?
  def allows_hide_ads?
    flags = (features || {}).with_indifferent_access
    return flags[:hide_ads] == true if flags.key?(:hide_ads)

    flags[:allow_invisible] == true || code == "gold"
  end

  # =========================================================
  # REGRAS DO PLANO — um lugar só (item 14 do painel do ADM 2)
  # =========================================================
  # A tela "Free, Plus e Gold" da Central, a tela Planos, Configurações e o app leem e
  # gravam aqui. nil = sem limite.
  #
  # Chaves em features:
  #   likes_right_unlimited / likes_right_limit  ois a cada LIKES_WINDOW (o app já usava)
  #   messages_per_24h  mensagens a cada MESSAGES_WINDOW. A CHAVE PRESENTE manda (null =
  #                     sem limite). Sem a chave vale o de antes: Free = Configurações
  #                     (free_messages_per_day), Plus e Gold sem limite.
  #   invisible_mode    modo oculto. A CHAVE PRESENTE manda; sem ela vale o de antes
  #                     (allow_invisible, ou o Gold).
  # As chaves novas só são gravadas pela Central depois desta versão, então nenhum
  # assinante perde o que tem por causa de um valor antigo esquecido no banco.
  LIKES_WINDOW    = 5.hours
  MESSAGES_WINDOW = 24.hours
  FREE_LIKES_FALLBACK = 47
  RANK = { "free" => 0, "plus" => 1, "gold" => 2 }.freeze

  def flags
    (features || {}).with_indifferent_access
  end

  def free? = code.to_s == "free" || name.to_s == "Free"
  def plus? = code.to_s == "plus" || name.to_s == "Plus"
  def gold? = code.to_s == "gold" || name.to_s == "Gold"

  def rank
    RANK[code.to_s] || (gold? ? 2 : plus? ? 1 : price_cents.to_i.positive? ? 1 : 0)
  end

  def likes_limit
    return nil if flags[:likes_right_unlimited] == true
    return flags[:likes_right_limit].to_i if flags[:likes_right_limit].present?

    free? ? FREE_LIKES_FALLBACK : nil
  end

  def messages_limit
    return (flags[:messages_per_24h].nil? ? nil : flags[:messages_per_24h].to_i) if flags.key?(:messages_per_24h)
    return AppConfig.app(:free_messages_per_day).to_i if free?
    return nil if plus? || gold? || flags[:unlimited_messages] == true

    dm = (flags[:direct_messages] || {}).with_indifferent_access
    return 0 if dm[:enabled] == false

    dm[:daily_limit].nil? ? nil : dm[:daily_limit].to_i
  end

  def allows_invisible?
    return flags[:invisible_mode] == true if flags.key?(:invisible_mode)

    flags[:allow_invisible] == true || gold?
  end

  def allows_reply_prompts?
    gold? || flags[:reply_prompts] == true
  end

  def feature?(key)
    flags[key] == true
  end

  # Soft delete - desativa o plano em vez de deletar
  def soft_delete
    update(active: false)
  end

  # Reativa um plano desativado
  def reactivate
    update(active: true)
  end

end


