module Api
  module V1
    module Admin
      # Tela Visitas da Central (grupo Site, etapa 4 do painel ADM 2).
      #
      #   GET   /api/v1/admin/visits?preset=today|7d|30d|custom&from=&to=   números do período
      #   GET   /api/v1/admin/visits/today                                  resumo da Visão geral
      #   GET   /api/v1/admin/visits/export?…                               planilha (CSV)
      #   PATCH /api/v1/admin/visits/settings  { enabled, policy_updated }  só o dono
      #   GET   /api/v1/admin/visits/links                                  links de divulgação
      #   POST  /api/v1/admin/visits/links  { link: { name, kind, destination } }
      #   PATCH /api/v1/admin/visits/links/:id  { link: { name, kind, destination, active } }
      #
      # Sem as tabelas (SQL da migration 20261229180000 ainda não rodado) responde 503
      # com o aviso, menos as configurações, que dizem o que falta.
      class VisitsController < BaseController
        before_action :require_tables!, except: :settings

        def show
          report = build_report
          render json: report.as_json.merge(settings: settings_json)
        end

        def today
          today = Time.zone.today
          s = SiteVisitsReport.new(from: today, to: today).summary(today.in_time_zone.all_day)
          render json: s.slice(:visits, :visitors, :signups).merge(online_now: SiteVisitsReport.online_now, enabled: SiteVisits.enabled?)
        end

        def export
          report = build_report
          send_data "\xEF\xBB\xBF#{report.to_csv}", filename: "geomatch_visitas_#{report.from}_#{report.to}.csv",
                                                     type: "text/csv; charset=utf-8", disposition: "attachment"
        end

        # Ligar só depois de atualizar a Política de Privacidade: só o dono, com a confirmação
        def settings
          require_owner!
          return if performed?

          on = ActiveModel::Type::Boolean.new.cast(params[:enabled]) == true
          if on && !SiteVisits.available?
            return render(json: { error: "Rode antes o SQL da migration 20261229180000 (visitas do site) no banco." }, status: :service_unavailable)
          end
          if on && ActiveModel::Type::Boolean.new.cast(params[:policy_updated]) != true
            return render(json: { error: "Antes de ligar, confirme que a Política de Privacidade já fala da contagem de visitas." }, status: :unprocessable_entity)
          end

          AppConfig.set("visits_enabled", on)
          audit!("visits_toggled", 0, ligado: on)
          render json: settings_json
        end

        def links
          render json: { links: SiteLink.order(created_at: :desc).map { |l| link_json(l) }, kinds: SiteLink::KINDS }
        end

        def create_link
          link = SiteLink.new(link_params.merge(created_by_id: current_api_user.id))
          return render_errors(link) unless link.save

          audit!("site_link_created", link.id, nome: link.name, endereco: link.public_path)
          render json: { link: link_json(link) }, status: :created
        end

        def update_link
          link = SiteLink.find(params[:id])
          return render_errors(link) unless link.update(link_params)

          audit!("site_link_updated", link.id, nome: link.name, ativo: link.active)
          render json: { link: link_json(link) }
        rescue ActiveRecord::RecordNotFound
          render json: { error: "Link não encontrado." }, status: :not_found
        end

        private

        def require_tables!
          return if SiteVisits.available? && SiteLink.available?

          render json: { error: "Rode o SQL da migration 20261229180000 (visitas do site) no banco.", settings: settings_json }, status: :service_unavailable
        end

        def build_report
          from, to = SiteVisitsReport.period(params[:preset], from: params[:from], to: params[:to])
          SiteVisitsReport.new(from: from, to: to)
        end

        def settings_json
          { enabled: SiteVisits.enabled?, available: SiteVisits.available?, geo_ready: SiteVisits::Geo.ready?,
            can_toggle: AdminRoles.owner?(current_api_user) }
        end

        def link_params
          params.require(:link).permit(:name, :kind, :destination, :active)
        end

        def link_json(link)
          url = "#{base_url}#{link.public_path}"
          visits = link.visits
          { id: link.id, name: link.name, slug: link.slug, kind: link.kind, kind_label: link.kind_label,
            destination: link.destination, active: link.active, url: url, created_at: link.created_at.iso8601,
            visits: visits.count, signups: visits.where.not(user_id: nil).distinct.count(:user_id),
            qr_svg: RQRCode::QRCode.new(url, level: :m).as_svg(module_size: 4, standalone: true, use_path: true, viewbox: true) }
        end

        def base_url
          ENV["APP_BASE_URL"].presence&.chomp("/") || request.base_url
        end
      end
    end
  end
end
