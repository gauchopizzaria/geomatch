module Api
  module V1
    module Admin
      # GET /api/v1/admin/activity — "Ao vivo" da Visão geral: os 30 acontecimentos mais
      # recentes. Texto sem dados sensíveis: só primeiro nome e cidade.
      class ActivityController < BaseController
        LIMIT = 30

        def index
          events = []
          User.order(created_at: :desc).limit(LIMIT).each do |user|
            events << event("signup", user.created_at, "#{first_name(user)} entrou#{" em #{user.city}" if user.city.present?}")
          end
          Match.includes(:user, :matched_user).order(created_at: :desc).limit(LIMIT).each do |match|
            events << event("match", match.created_at, "#{first_name(match.user)} e #{first_name(match.matched_user)} se conectaram")
          end
          MimoTransaction.completed.includes(:sender, :receiver, :mimo_item).order(created_at: :desc).limit(LIMIT).each do |mimo|
            to = mimo.receiver ? first_name(mimo.receiver) : "um convidado"
            events << event("mimo", mimo.created_at, "#{first_name(mimo.sender)} mandou #{mimo.display_icon} #{mimo.display_label} para #{to}".squish)
          end
          Payment.approved.where(payment_type: %w[plan_purchase subscription_charge]).includes(:user, :plan)
                 .order(paid_at: :desc).limit(LIMIT).each do |payment|
            events << event("subscription", payment.paid_at || payment.updated_at, "#{first_name(payment.user)} assinou o #{payment.plan&.name}")
          end
          AdminLog.where(action: "verify_user").order(created_at: :desc).limit(LIMIT).each do |log|
            user = User.find_by(id: log.target_id)
            events << event("verified", log.created_at, "#{first_name(user)} verificou a identidade") if user
          end
          Report.order(created_at: :desc).limit(LIMIT).each do |report|
            events << event("report", report.created_at, "Nova denúncia: #{Report.respond_to?(:category_label) ? Report.category_label(report.category) : report.category}")
          end
          WithdrawalRequest.where(status: "paid").includes(:user).order(processed_at: :desc).limit(LIMIT).each do |request|
            events << event("payout", request.processed_at || request.updated_at, "Saque de #{Money.new(request.amount_cents, 'BRL').format} pago para #{first_name(request.user)}")
          end

          render json: { events: events.select { |e| e[:at] }.sort_by { |e| e[:at] }.reverse.first(LIMIT) }
        end

        private

        def event(kind, at, text)
          { kind: kind, at: at&.iso8601, text: text }
        end
      end
    end
  end
end
