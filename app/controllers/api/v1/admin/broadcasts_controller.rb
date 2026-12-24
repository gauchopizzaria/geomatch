module Api
  module V1
    module Admin
      # Tela "Comunicação" da Central: push para um segmento, agora ou agendado. Usa os
      # Avisos (Announcement + AnnouncementDeliveryJob) — só push, sem a folha "Novidade"
      # (essa fica para os avisos de atualização em /admin/avisos).
      #
      #   GET  /api/v1/admin/broadcasts
      #   GET  /api/v1/admin/broadcasts/estimate?city&plan&gender&inactive_days&category → { reach }
      #   POST /api/v1/admin/broadcasts { broadcast: { title, body, deeplink, scheduled_at, segment, category } }
      #
      # category: "promotional" (padrão — só quem autorizou promoções) ou "service".
      class BroadcastsController < BaseController
        def index
          list = Announcement.includes(:sent_by).order(Arel.sql("COALESCE(scheduled_at, sent_at) DESC NULLS LAST")).limit(50)
          render json: { broadcasts: list.map { |a| broadcast_json(a) } }
        end

        def estimate
          announcement = Announcement.new(segment: segment_from(params), **category_attrs(params[:category]))
          render json: { reach: announcement.push_audience_scope.count, accounts: announcement.audience_scope.count }
        end

        def create
          data = params.require(:broadcast)
          when_at = parse_time(data[:scheduled_at])
          when_at = nil if when_at && when_at <= 1.minute.from_now

          announcement = Announcement.new(
            title: data[:title], body: data[:body], link_url: data[:deeplink].presence,
            send_push: true, show_in_app: false, segment: segment_from(data[:segment] || {}),
            **category_attrs(data[:category]),
            sent_by: current_api_user,
            status: when_at ? "scheduled" : "sending",
            scheduled_at: when_at, sent_at: when_at || Time.current
          )
          announcement.recipients_count = announcement.audience_scope.count

          if announcement.save
            job = when_at ? AnnouncementDeliveryJob.set(wait_until: when_at) : AnnouncementDeliveryJob
            job.perform_later(announcement.id)
            audit!("broadcast_sent", announcement, title: announcement.title, segment: announcement.segment, scheduled_at: when_at&.iso8601)
            render json: { broadcast: broadcast_json(announcement) }, status: :created
          else
            render_errors(announcement)
          end
        end

        private

        # Sem a coluna (migration não aplicada) o campo é ignorado
        def category_attrs(value)
          return {} unless Announcement.column_names.include?("category")

          { category: Announcement::CATEGORIES.include?(value.to_s) ? value.to_s : "promotional" }
        end

        def segment_from(source)
          source = source.respond_to?(:to_unsafe_h) ? source.to_unsafe_h : source.to_h
          source.stringify_keys.slice(*Announcement::SEGMENT_KEYS).compact_blank
        end

        def parse_time(value)
          value.present? ? Time.zone.parse(value.to_s) : nil
        rescue ArgumentError
          nil
        end

        def broadcast_json(announcement)
          { id: announcement.id, title: announcement.title, body: announcement.body, deeplink: announcement.link_url,
            segment: announcement.segment, status: announcement.scheduled? ? "scheduled" : "sent",
            scheduled_at: announcement.scheduled_at&.iso8601, sent_at: announcement.scheduled? ? nil : announcement.sent_at&.iso8601,
            reach: announcement.send_push ? announcement.push_recipients_count.nonzero? || announcement.push_audience_scope.count : announcement.recipients_count,
            delivered: announcement.push_delivered_count, opens: nil,
            in_app: announcement.show_in_app, sent_by: announcement.sent_by&.display_name,
            category: announcement.promotional? ? "promotional" : "service" }
        end
      end
    end
  end
end
