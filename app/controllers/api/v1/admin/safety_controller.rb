module Api
  module V1
    module Admin
      # Segurança na Central: uso da Central de Segurança (SafetyEvent), bloqueios,
      # denúncias e banimentos. PATCH /safety/panic/:id/follow_up marca que a equipe acompanhou.
      class SafetyController < BaseController
        def show
          since = 30.days.ago
          users = [ User.count, 1 ].max
          reports_30d = Report.where(created_at: since..).count
          hours = Report.where.not(resolved_at: nil).where(resolved_at: 90.days.ago..)
                        .pluck(:created_at, :resolved_at).map { |a, b| (b - a) / 3600.0 }.sort
          events = SafetyEvent.where(created_at: since..)

          render json: {
            kpis: {
              location_shares_30d: events.shares.count,
              panic_alerts_30d: events.panic.count,
              blocks_30d: Block.where(created_at: since..).count,
              unmatches_30d: nil, # match desfeito não deixa rastro no banco
              reports_per_1k: (reports_30d * 1000.0 / users).round(1),
              median_report_response_hours: hours.empty? ? nil : hours[hours.size / 2].round(1),
              banned_30d: User.where(banned_at: since..).count,
              kyc_verified_pct: pct(User.where(verified: true).count, users)
            },
            daily: daily(since),
            panic_by_hour: panic_by_hour(events),
            recent_panic: SafetyEvent.panic.includes(:user).order(created_at: :desc).limit(20).map do |event|
              { id: event.id, user: { id: event.user_id, name: event.user&.display_name }, at: event.created_at.iso8601,
                city: event.city || event.user&.city, had_location: event.had_location, followed_up: event.followed_up_at.present? }
            end
          }
        end

        def follow_up
          event = SafetyEvent.panic.find(params[:id])
          event.update!(followed_up_at: Time.current, followed_up_by: current_api_user)
          audit!("panic_followed_up", event, user_id: event.user_id)
          render json: { id: event.id, followed_up: true }
        end

        private

        def daily(since)
          tz = "DATE(created_at AT TIME ZONE 'America/Sao_Paulo')"
          shares = SafetyEvent.shares.where(created_at: since..).group(Arel.sql(tz)).count
          panic  = SafetyEvent.panic.where(created_at: since..).group(Arel.sql(tz)).count
          blocks = Block.where(created_at: since..).group(Arel.sql(tz)).count
          (0..29).to_a.reverse.map do |back|
            day = (Time.current - back.days).in_time_zone("Brasilia").to_date
            { date: day.iso8601, shares: shares[day].to_i, panic: panic[day].to_i, blocks: blocks[day].to_i }
          end
        end

        def panic_by_hour(events)
          hours = Array.new(24, 0)
          events.panic.pluck(:created_at).each { |at| hours[at.in_time_zone("Brasilia").hour] += 1 }
          hours
        end
      end
    end
  end
end
