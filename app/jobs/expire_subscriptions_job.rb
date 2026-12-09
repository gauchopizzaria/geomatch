class ExpireSubscriptionsJob < ApplicationJob
  queue_as :default

  def perform
    User.expired_premium.find_each do |user|
      # Assinatura no cartão ainda ativa: o Mercado Pago tenta a cobrança de novo nos dias
      # seguintes — o plano não cai no dia do vencimento (Subscription::RENEWAL_GRACE)
      next if renewing?(user)

      user.downgrade_to_free!
    end
  end

  private

  def renewing?(user)
    user.premium_until.present? &&
      user.premium_until > Subscription::RENEWAL_GRACE.ago &&
      user.subscriptions.authorized.exists?
  end
end
