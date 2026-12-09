# Assinatura mensal no cartão de crédito pelo Mercado Pago (API de Assinaturas,
# "preapproval"). A pessoa cadastra o cartão na página do Mercado Pago e ele cobra
# sozinho a cada `frequency_months` meses.
#
# Situação (espelho da do Mercado Pago, atualizada por MercadoPago::SubscriptionService.sync!):
#   pending    — criada, a pessoa ainda não autorizou o cartão na página do Mercado Pago
#   authorized — ativa: o Mercado Pago cobra todo mês
#   paused     — pausada no Mercado Pago (não cobra)
#   cancelled  — cancelada (pela pessoa, pelo admin, pelo Mercado Pago depois de
#                cobranças recusadas, ou trocada por outra assinatura)
#
# Cada cobrança vira um Payment (payment_type "subscription_charge"); a aprovada
# estende o plano (PaymentStateMachine#sync_user_plan_from_subscription_charge!).
# Cancelar não tira o plano na hora: ele vale até o fim do período já pago
# (users.premium_until) e depois o ExpireSubscriptionsJob devolve ao Free.
class Subscription < ApplicationRecord
  STATUSES = %w[pending authorized paused cancelled].freeze
  # Cobrança recusada: o Mercado Pago tenta de novo nos dias seguintes. Enquanto a
  # assinatura segue autorizada, o plano não cai no dia do vencimento.
  RENEWAL_GRACE = 7.days

  belongs_to :user
  belongs_to :plan
  has_many :payments, dependent: :nullify

  monetize :amount_cents, as: "amount", with_model_currency: :amount_currency

  validates :status, inclusion: { in: STATUSES }
  validates :frequency_months, numericality: { only_integer: true, greater_than: 0 }

  scope :authorized, -> { where(status: "authorized") }
  scope :pending,    -> { where(status: "pending") }
  scope :open,       -> { where(status: %w[pending authorized paused]) }

  STATUSES.each do |name|
    define_method(:"#{name}?") { status == name }
  end

  def cancellable?
    %w[pending authorized paused].include?(status)
  end
end
