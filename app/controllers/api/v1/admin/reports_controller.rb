module Api
  module V1
    module Admin
      # GET  /api/v1/admin/reports
      # PATCH /api/v1/admin/reports/:id/resolve
      class ReportsController < BaseController
        ITEMS_PER_PAGE = 20

        def index
          base = Report.includes(:reporter).with_attached_photos.order(created_at: :desc)
          base = base.includes(:reported_user) if Report.reported_user_column?
          base = base.by_category(params[:category]) if params[:category].present?

          case params[:status]
          when 'pending'  then base = base.pending
          when 'resolved' then base = base.resolved
          end

          page        = [params[:page].to_i, 1].max
          total       = base.count
          @reports    = base.offset((page - 1) * ITEMS_PER_PAGE).limit(ITEMS_PER_PAGE)

          @pagination = {
            current_page: page,
            total_pages:  [(total / ITEMS_PER_PAGE.to_f).ceil, 1].max,
            total_count:  total
          }

          @stats = {
            pending:  Report.pending.count,
            resolved: Report.resolved.count,
            banned:   User.where.not(banned_at: nil).count
          }

          @by_category = Report::CATEGORIES.index_with { |cat| Report.where(category: cat).count }
          @reports_against = if Report.reported_user_column?
                               ids = @reports.map(&:reported_user_id).compact
                               ids.any? ? Report.where(reported_user_id: ids).group(:reported_user_id).count : {}
                             else
                               {}
                             end
          # Mediana do tempo até resolver (denúncias resolvidas nos últimos 90 dias)
          hours = Report.where.not(resolved_at: nil).where(resolved_at: 90.days.ago..)
                        .pluck(:created_at, :resolved_at).map { |created, resolved| (resolved - created) / 3600.0 }.sort
          @stats[:median_response_hours] = hours.empty? ? nil : hours[hours.size / 2].round(1)
        rescue => e
          render json: {
            error:     e.class.to_s,
            message:   e.message,
            backtrace: e.backtrace&.first(5)
          }, status: :internal_server_error
        end

        def resolve
          report = Report.find(params[:id])
          if report.resolved?
            report.update!(resolved_at: nil)   # toggle: unresolve
            audit!('reopen_report', report, category: report.category)
            render json: { id: report.id, resolved: false, resolved_at: nil }
          else
            report.resolve!
            audit!('resolve_report', report, category: report.category)
            render json: { id: report.id, resolved: true, resolved_at: report.resolved_at }
          end
        end
      end
    end
  end
end
