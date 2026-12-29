module Api
  module V1
    module Admin
      # GET /api/v1/admin/stats — números do topo da Central e os contadores do menu
      # (verificações, denúncias, saques pendentes).
      class StatsController < BaseController
        def show
          now = Time.current
          @show_money = AdminRoles::MONEY_AREAS.any? { |area| can_area?(area) }
          paying = AdminMetrics.paying_users

          @stats = {
            total_users:              User.count,
            active_now:               User.where('last_seen_at > ?', 5.minutes.ago).count,
            new_today:                User.where('created_at > ?', now.beginning_of_day).count,
            dau:                      User.where('last_seen_at > ?', 24.hours.ago).count,
            mau:                      User.where('last_seen_at > ?', 30.days.ago).count,
            verified:                 User.where(verified: true).count,
            total_matches:            Match.count,
            messages_today:           Message.where('created_at > ?', now.beginning_of_day).count,
            matches_7d:               Match.where(created_at: 7.days.ago..).count,
            real_connections_7d:      AdminMetrics.real_connections(7.days.ago..now),
            real_connections_prev_7d: AdminMetrics.real_connections(14.days.ago..7.days.ago),
            pending_reports:          Report.pending.count,
            pending_kyc:              AdminMetrics.pending_kyc_scope.count,
            reported_stories:         0, # stories ainda não têm denúncia no app
            pending_photos:           PhotoReview.available? ? PhotoReview.where(status: 'pending').count : 0, # filtro de fotos (item 11)
            pending_payouts:          WithdrawalRequest.where(status: 'pending').count,
            banned_users:             User.where.not(banned_at: nil).count,
            subscriptions_count:      paying.count,
            mrr_cents:                AdminMetrics.mrr_cents
          }
        end
      end
    end
  end
end
