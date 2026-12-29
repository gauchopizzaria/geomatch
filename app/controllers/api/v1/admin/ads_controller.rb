module Api
  module V1
    module Admin
      # Tela "Anúncios" da Central (item 17 do painel do ADM 2), no grupo Receita.
      #   GET    /api/v1/admin/ads                 → anúncios, números e os ajustes (13, 3, 5 s)
      #   POST   /api/v1/admin/ads                 → cria (multipart: ad[...] + ad[media])
      #   PATCH  /api/v1/admin/ads/:id             → muda textos, botões, público, datas, pausa/retoma
      #   DELETE /api/v1/admin/ads/:id             → tira do ar (fica guardado com os números)
      #   PATCH  /api/v1/admin/ads/settings        → 1 a cada N pessoas, até M a cada 5 h, segundos do "Pular"
      #   GET    /api/v1/admin/ads/diagnose?q=     → "Por que não aparece?" para uma pessoa (e-mail, ID ou nome)
      # Quem criou, mudou ou tirou cada anúncio vai para a Auditoria.
      class AdsController < BaseController
        FIELDS = %i[brand title phrase highlight site_url site_label instagram whatsapp adult footer_notice
                    placement city min_age max_age starts_at ends_at active video_seconds].freeze
        SETTINGS_RANGE = { "ads_every_people" => 1..100, "ads_max_per_window" => 0..20, "ads_skip_seconds" => 0..30 }.freeze

        before_action :require_table!

        def index
          scope = params[:all].present? ? Ad.all : Ad.not_archived
          ads = scope.with_attached_media.order(created_at: :desc).limit(300)
          render json: { ads: ads.map { |ad| ad_json(ad) }, settings: AdSlot.settings,
                         placements: Ad::PLACEMENTS, plans: Ad::PLAN_CODES, max_video_seconds: Ad::MAX_VIDEO_SECONDS }
        end

        def create
          ad = Ad.new(ad_attrs.merge(created_by_id: current_api_user.id))
          attach_media(ad)
          if ad.save
            audit!("ad_created", ad, marca: ad.brand, titulo: ad.title, lugar: Ad::PLACEMENTS[ad.placement])
            render json: { ad: ad_json(ad) }, status: :created
          else
            render json: { error: ad.errors.full_messages.to_sentence }, status: :unprocessable_entity
          end
        end

        def update
          ad = Ad.not_archived.find(params[:id])
          ad.assign_attributes(ad_attrs)
          attach_media(ad)
          changes = ad.changes.except("updated_at").transform_values { |(from, to)| [ from, to ] }
          changes["midia"] = "trocada" if ad.attachment_changes.any?
          if ad.save
            audit!("ad_updated", ad, marca: ad.brand, mudancas: changes)
            render json: { ad: ad_json(ad.reload) }
          else
            render json: { error: ad.errors.full_messages.to_sentence }, status: :unprocessable_entity
          end
        rescue ActiveRecord::RecordNotFound
          render json: { error: "Anúncio não encontrado." }, status: :not_found
        end

        def destroy
          ad = Ad.not_archived.find(params[:id])
          ad.update_columns(archived_at: Time.current, active: false, updated_at: Time.current)
          audit!("ad_removed", ad, marca: ad.brand, titulo: ad.title, apareceu: ad.impressions_count, toques: ad.clicks)
          render json: { ok: true }
        rescue ActiveRecord::RecordNotFound
          render json: { error: "Anúncio não encontrado." }, status: :not_found
        end

        def settings
          incoming = params.require(:settings).permit(*SETTINGS_RANGE.keys).to_h
          clean = {}
          incoming.each do |key, value|
            number = Integer(value.to_s, exception: false)
            unless number && SETTINGS_RANGE[key].cover?(number)
              return render(json: { error: "Valor fora do permitido (#{SETTINGS_RANGE[key].min} a #{SETTINGS_RANGE[key].max})." }, status: :unprocessable_entity)
            end
            clean[key] = number
          end
          before = AdSlot.settings
          AppConfig.update_app_settings!(clean)
          audit!("ads_settings_updated", 0, antes: before.slice(*clean.keys), depois: clean)
          render json: { settings: AdSlot.settings }
        end

        # Só lê (AdSlot.explain): não mexe no contador da pessoa nem gasta anúncio.
        def diagnose
          user = find_person(params[:q])
          return render(json: { error: "Ninguém encontrado com esse e-mail, ID ou nome." }, status: :not_found) unless user

          plan = user.effective_plan
          render json: AdSlot.explain(user).merge(
            person: { id: user.id, name: user.display_name, plan: plan&.name || "Free", plan_code: plan&.code || "free",
                      city: user.city, age: user.age, can_hide: user.can_hide_ads? }
          )
        end

        private

        def find_person(raw)
          q = raw.to_s.strip
          return nil if q.blank?
          return User.find_by(id: q) if q.match?(/\A\d+\z/)
          return User.find_by("LOWER(email) = ?", q.downcase) if q.include?("@") && !q.start_with?("@")

          User.where("LOWER(username) = ?", q.delete_prefix("@").downcase).order(:id).first
        end

        def require_table!
          return if Ad.available?

          render json: { error: "Rode o SQL da migration 20261229160000 (anúncios) no banco." }, status: :service_unavailable
        end

        def ad_attrs
          raw = params.require(:ad)
          fields = Ad.column_names.include?("share_button") ? FIELDS + [ :share_button ] : FIELDS
          attrs = raw.permit(*fields, plan_codes: []).to_h.symbolize_keys
          attrs[:plan_codes] = raw[:plan_codes].to_s.split(",") if raw[:plan_codes].is_a?(String)
          %i[min_age max_age video_seconds].each { |k| attrs[k] = attrs[k].presence&.to_i if attrs.key?(k) }
          %i[starts_at ends_at].each { |k| attrs[k] = attrs[k].presence if attrs.key?(k) }
          attrs
        end

        def attach_media(ad)
          file = params.dig(:ad, :media)
          return unless file.respond_to?(:content_type)

          ad.media.attach(file)
          ad.media_kind = file.content_type.to_s.start_with?("video/") ? "video" : "image"
        end

        def ad_json(ad)
          {
            id: ad.id, brand: ad.brand, title: ad.title, phrase: ad.phrase, highlight: ad.highlight,
            site_url: ad.site_url, site_label: ad.site_label, instagram: ad.instagram, whatsapp: ad.whatsapp,
            adult: ad.adult, footer_notice: ad.footer_notice, placement: ad.placement,
            placement_label: Ad::PLACEMENTS[ad.placement], plan_codes: ad.plan_codes, city: ad.city_filter,
            min_age: ad.min_age, max_age: ad.max_age, starts_at: ad.starts_at, ends_at: ad.ends_at,
            active: ad.active, status: ad.status, media_kind: ad.media_kind, video_seconds: ad.video_seconds,
            media_url: (rails_blob_path(ad.media, only_path: true) if ad.media.attached?),
            buttons: ad.buttons, share_button: ad.offers_share?, impressions: ad.impressions_count, clicks: ad.clicks,
            created_at: ad.created_at
          }
        end
      end
    end
  end
end
