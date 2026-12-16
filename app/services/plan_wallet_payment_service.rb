# Renova (ou compra) 1 período de um plano pago usando o saldo da própria carteira —
# sem Mercado Pago nem Pix: o dinheiro já está no GeoMatch (UserWallet).
#
# Débito da carteira + Payment "plan_purchase" já aprovado + plano/premium_until
# acontecem numa única transação, com with_lock na carteira (mesma técnica de
# MimoWalletPaymentService): se qualquer passo falhar, nada muda — nem o saldo.
#
# O Payment aprovado entra na receita de planos do admin como qualquer compra avulsa
# (AdminMetrics.plan_revenue_cents) e aparece no extrato da carteira como saída
# (WalletsController#transactions). provider "wallet" separa este caso dos pagos no
# Mercado Pago/Inter; o valor cobrado fica em provider_payload.
#
# Dias: os mesmos do Checkout Pro (PaymentStateMachine#sync_user_plan_from_payment!):
# renovar o mesmo plano antes de vencer soma os dias que faltavam.
class PlanWalletPaymentService
  class Error < StandardError; end
  class InsufficientBalanceError < Error; end
  class UnavailableError < Error; end

  PROVIDER = "wallet".freeze

  def self.call(user:, plan:)
    new(user, plan).call
  end

  # Mostrar o botão "Pagar com o saldo"? Carteira ligada, plano pago e ativo, saldo
  # livre suficiente e sem assinatura no cartão deste plano (ela já renova sozinha).
  def self.offer?(user, plan)
    return false if user.nil? || plan.nil?
    return false unless available?(user, plan)

    balance_cents(user) >= plan.price_cents.to_i
  end

  # Cortesia do admin (premium_until a 100 anos, PaymentStateMachine) não paga nada.
  def self.available?(user, plan)
    AppConfig.app(:wallet_enabled) == true &&
      plan.active? && plan.price_cents.to_i.positive? &&
      !(user.premium_until.present? && user.premium_until > 10.years.from_now) &&
      !user.subscriptions.authorized.exists?(plan_id: plan.id)
  end

  # Saldo que pode ser usado: o total menos o que está reservado em saques pedidos.
  # Mimos recebidos há menos de 2 dias também valem (a trava é só para sacar).
  def self.balance_cents(user)
    user.wallet&.available_balance_cents.to_i
  end

  # Até quando o plano fica ativo depois de pagar (para o texto de confirmação).
  # Mesma conta de PaymentStateMachine#renewal_base.
  def self.new_expiry(user, plan)
    now = Time.current
    base = user.plan_id == plan.id && user.premium_until.present? && user.premium_until > now ? user.premium_until : now
    base + plan.duration_days.days
  end

  def initialize(user, plan)
    @user = user
    @plan = plan
  end

  def call
    raise UnavailableError, "Este plano não pode ser pago com o saldo agora." unless self.class.available?(user, plan)

    price = plan.price_cents.to_i
    payment = nil

    ActiveRecord::Base.transaction do
      debit!(price)
      payment = Payment.create!(user: user, plan: plan, payment_type: :plan_purchase, provider: PROVIDER,
                                provider_payload: { "source" => "wallet", "amount_cents" => price })
      payment.approve!
      payment.update!(paid_at: Time.current)
    end

    user.reload
    payment
  rescue Error
    raise
  rescue StandardError => e
    Rails.logger.error "[PlanWalletPaymentService] Falha ao pagar plano com saldo — user=#{user&.id} plan=#{plan&.id}: #{e.class}: #{e.message}"
    raise
  end

  private

  attr_reader :user, :plan

  def debit!(price)
    wallet = user.wallet
    raise InsufficientBalanceError, "Você ainda não tem saldo na carteira." if wallet.nil?

    wallet.with_lock do
      raise InsufficientBalanceError, "Saldo insuficiente para pagar o #{plan.name}." if wallet.available_balance_cents < price

      wallet.update!(balance_cents: wallet.balance_cents - price)
    end
  end
end
