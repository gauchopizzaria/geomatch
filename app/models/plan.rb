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

  # Soft delete - desativa o plano em vez de deletar
  def soft_delete
    update(active: false)
  end

  # Reativa um plano desativado
  def reactivate
    update(active: true)
  end

end


