module Api
  module V1
    module Admin
      # Tela "Free, Plus e Gold" (item 14 do painel do ADM 2): os três planos lado a lado.
      #   GET   /api/v1/admin/tiers       → preço, ois, mensagens e recursos de cada um
      #   PATCH /api/v1/admin/tiers/:id   → { tier: { price_cents, likes_limit, messages_limit, features: {...} } }
      # Tudo passa por PlanRules (um lugar só): vale no app na hora, menos o que piora
      # para quem já paga — esse fica para a renovação, com aviso.
      class TiersController < BaseController
        CODES = %w[free plus gold].freeze

        def index
          plans = CODES.filter_map { |code| Plan.find_by(code: code) }
          render json: { tiers: plans.map { |plan| tier_json(plan) }, features: PlanRules::FEATURES,
                         windows: { likes_hours: (Plan::LIKES_WINDOW / 3600).to_i, messages_hours: (Plan::MESSAGES_WINDOW / 3600).to_i } }
        end

        def update
          plan = Plan.where(code: CODES).find(params[:id])
          incoming = params.require(:tier).permit(:price_cents, :likes_limit, :messages_limit, features: PlanRules::FEATURES.keys).to_h
          old_price = plan.price_cents
          result = PlanRules.update!(plan, incoming, admin: current_api_user)
          return render(json: { error: result.error }, status: :unprocessable_entity) unless result.ok

          alert_price_change!("Plano #{plan.name}", money_label(old_price), money_label(plan.price_cents)) if old_price != plan.price_cents
          render json: { tier: tier_json(plan.reload), kept_until_renewal: result.kept.keys }
        rescue ActiveRecord::RecordNotFound
          render json: { error: "Plano não encontrado." }, status: :not_found
        end

        private

        def tier_json(plan)
          snap = PlanRules.snapshot(plan)
          kept = plan.flags[:grandfathered]
          {
            id: plan.id, code: plan.code, name: plan.name, price_cents: plan.price_cents, active: plan.active,
            likes_limit: snap["likes_limit"], messages_limit: snap["messages_limit"], features: snap["features"],
            subscribers: plan.free? ? plan.users.count : plan.users.where("premium_until > ?", Time.current).count,
            coupon_users: User.column_names.include?("coupon_plan_id") ? User.where(coupon_plan_id: plan.id).where("coupon_plan_until > ?", Time.current).count : 0,
            kept_until_renewal: kept.is_a?(Hash) ? { since: kept["since"], rules: (kept["values"] || {}).keys } : nil
          }
        end
      end
    end
  end
end
