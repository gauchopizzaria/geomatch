module Api
  module V1
    module Admin
      # GET /api/v1/admin/funnel?days=30 — das contas criadas no período, quantas chegaram
      # a cada passo: foto → localização → verificação → like → match → mensagem → pagou.
      class FunnelController < BaseController
        def show
          days  = days_param(30)
          users = User.where(created_at: days.days.ago..)
          ids   = users.select(:id)

          paid = Payment.approved.where(user_id: ids, payment_type: %w[plan_purchase subscription_charge]).distinct.pluck(:user_id)
          gave = MimoTransaction.completed.where(sender_id: ids).distinct.pluck(:sender_id)

          steps = [
            [ "signup",   "Criou conta",             users.count ],
            [ "photo",    "Subiu foto",              users.joins(:avatar_attachment).distinct.count ],
            [ "location", "Liberou localização",     users.where.not(latitude: nil).or(users.where.not(last_location_updated_at: nil)).count ],
            [ "kyc",      "Verificou identidade",    users.where(verified: true).count ],
            [ "like",     "Deu o 1º oi",             Like.positive.where(liker_id: ids).distinct.count(:liker_id) ],
            [ "match",    "Teve o 1º match",         Match.where(user_id: ids).pluck(:user_id).concat(Match.where(matched_user_id: ids).pluck(:matched_user_id)).uniq.size ],
            [ "message",  "Trocou mensagem",         Message.where(sender_id: ids).distinct.count(:sender_id) ],
            [ "paid",     "Assinou ou mandou mimo",  (paid | gave).size ]
          ]

          render json: { period_days: days, steps: steps.map { |key, label, count| { key: key, label: label, count: count } } }
        end
      end
    end
  end
end
