# Cupom (item 15 do painel do ADM 2): dá o plano escolhido (Plus ou Gold) inteiro por
# duration_days. Ativação em CouponActivation (trava a última vaga) pelo site, em
# /cupom/CODIGO — no app do iPhone o campo de cupom fica escondido (regra 3.1.1 da Apple).
class Coupon < ApplicationRecord
  KINDS = {
    "event" => "Evento", "partnership" => "Parceria", "gift" => "Presente",
    "promoter" => "Divulgador", "unique" => "Códigos únicos"
  }.freeze
  PLAN_CODES = %w[plus gold].freeze

  has_many :user_coupons, dependent: :restrict_with_error # pausar, nunca apagar quem usou
  has_many :users, through: :user_coupons

  validates :code, presence: true, uniqueness: true, format: { with: /\A[A-Z0-9_-]{3,40}\z/, message: "use só letras, números, - e _ (3 a 40)" }
  # Por enquanto só há um tipo de desconto: o plano por N dias.
  validates :discount_type, presence: true, inclusion: { in: %w[free_access] }
  validates :duration_days, presence: true, numericality: { greater_than: 0, less_than_or_equal_to: 366 },
                            if: -> { discount_type == "free_access" }
  validates :plan_codes, presence: true, if: -> { discount_type == "free_access" }
  validates :used_count, numericality: { greater_than_or_equal_to: 0 }
  validates :usage_limit, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validate :kind_known

  before_validation { self.code = code.to_s.strip.upcase if code.present? }

  # Cupons ativos e ainda não expirados.
  scope :active, -> { where(active: true).where("expires_at IS NULL OR expires_at > ?", Time.current) }

  def self.details?
    column_names.include?("kind")
  end

  # Cupom disponível para uso: ativo, já começou, não expirado e dentro do limite global.
  # usage_limit nil OU 0 = ilimitado (a restrição por usuário é feita via UserCoupon).
  def available?
    active? && started? &&
      (expires_at.nil? || expires_at > Time.current) &&
      (usage_limit.nil? || usage_limit.zero? || used_count < usage_limit)
  end

  def started?
    !has_attribute?(:starts_at) || starts_at.nil? || starts_at <= Time.current
  end

  # O plano que o cupom dá: o melhor entre os códigos (gold > plus)
  def granted_plan
    codes = Array(plan_codes).map(&:to_s)
    Plan.where(code: codes).max_by(&:rank)
  end

  def kind_label
    KINDS[has_attribute?(:kind) ? kind : "event"] || "Evento"
  end

  def increment_usage!
    increment!(:used_count)
  end

  private

  def kind_known
    return unless has_attribute?(:kind)

    errors.add(:kind, "desconhecido") unless KINDS.key?(kind.to_s)
  end
end
