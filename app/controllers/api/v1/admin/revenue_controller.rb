module Api
  module V1
    module Admin
      # GET /api/v1/admin/revenue — receita da Central: planos (avulso e assinatura no
      # cartão), taxa dos mimos e mensagens avulsas. Valores em centavos.
      #
      # MRR = soma do preço mensal dos planos pagos válidos agora (sem cortesias do admin).
      # mrr_prev = receita de planos dos 30 dias anteriores ao último mês (no GeoMatch quase
      # todo plano é mensal, então é a melhor aproximação do MRR de um mês atrás).
      class RevenueController < BaseController
        def show
          now   = Time.current
          last  = 30.days.ago..now
          prev  = 60.days.ago...30.days.ago

          subs_30d  = AdminMetrics.plan_revenue_cents(last)
          mimo_30d  = AdminMetrics.mimo_fees_cents(last)
          avulso_30 = AdminMetrics.avulso_revenue_cents(last)
          revenue_30d  = subs_30d + mimo_30d + avulso_30
          revenue_prev = AdminMetrics.plan_revenue_cents(prev) + AdminMetrics.mimo_fees_cents(prev) + AdminMetrics.avulso_revenue_cents(prev)

          mrr     = AdminMetrics.mrr_cents
          paying  = AdminMetrics.paying_users.count
          mau     = User.where("last_seen_at > ?", 30.days.ago).count
          churn   = churn_pct(prev, last)
          arppu   = paying.positive? ? (subs_30d.to_f / paying).round : 0

          render json: {
            mrr_cents: mrr,
            mrr_prev_cents: AdminMetrics.plan_revenue_cents(prev),
            arr_cents: mrr * 12,
            paying_users: paying,
            arppu_cents: arppu,
            conversion_pct: pct(paying, mau),
            churn_pct: churn,
            ltv_cents: churn.positive? ? (arppu / (churn / 100.0)).round : nil,
            revenue_30d_cents: revenue_30d,
            revenue_prev_30d_cents: revenue_prev,
            by_source_30d: { subscriptions_cents: subs_30d, mimo_fees_cents: mimo_30d, avulso_cents: avulso_30 },
            mimo_fees: MimoFeeCalculator.rates_pct,
            by_plan: by_plan(prev, last),
            months: months(now),
            upgrade_triggers: [] # o app ainda não grava de onde a pessoa tocou em "Assinar"
          }
        end

        private

        # Quem pagou plano no mês anterior e não pagou de novo neste mês
        def churn_pct(prev, last, plan_id: nil)
          scope = Payment.approved.where(payment_type: %w[plan_purchase subscription_charge])
          scope = scope.where(plan_id: plan_id) if plan_id
          before = scope.where(paid_at: prev).distinct.pluck(:user_id)
          return 0.0 if before.empty?

          renewed = scope.where(paid_at: last, user_id: before).distinct.pluck(:user_id)
          active_card = Subscription.authorized.where(user_id: before).distinct.pluck(:user_id)
          lost = before - renewed - active_card
          pct(lost.size, before.size)
        end

        def by_plan(prev, last)
          free = AdminMetrics.free_plan
          Plan.where(active: true).where.not(id: free&.id).order(:price_cents).map do |plan|
            subscribers = plan.users.where("premium_until > ?", Time.current).count
            { name: plan.name, subscribers: subscribers,
              mrr_cents: subscribers * plan.price_cents / [ plan.duration_months, 1 ].max,
              churn_pct: churn_pct(prev, last, plan_id: plan.id) }
          end
        end

        def months(now)
          (0..11).to_a.reverse.map do |back|
            start = (now - back.months).beginning_of_month
            range = start..start.end_of_month
            { month: I18n.l(start, format: "%b").delete(".").downcase,
              subscriptions_cents: AdminMetrics.plan_revenue_cents(range),
              mimo_fees_cents: AdminMetrics.mimo_fees_cents(range),
              avulso_cents: AdminMetrics.avulso_revenue_cents(range) }
          end
        end
      end
    end
  end
end
