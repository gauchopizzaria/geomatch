module Api
  module V1
    module Admin
      # Configurações do app na Central (GET/PATCH /api/v1/admin/app_settings).
      # Guardadas em AppConfig "app_settings"; as curtidas do Free ficam no plano Free
      # (features.likes_right_limit), que é o que User#can_like? lê.
      #
      # Onde cada uma vale no app:
      #   map_radius_m            → alcance do radar do mapa (discover_3d)
      #   free_likes_per_day      → curtidas do Free a cada 5 h (plano Free)
      #   free_messages_per_day   → mensagens do Free por 24 h (User#can_send_message?)
      #   max_photos              → fotos do perfil (principal + álbum)
      #   stories_enabled/_hours  → publicar story / quanto tempo fica no ar
      #   mimos_enabled           → enviar mimos (MimoRules)
      #   wallet_enabled          → depositar e sacar (WalletsController)
      #   city_search_enabled     → Explorar cidades (discover_3d/gallery)
      #   voice_messages_enabled  → mensagens de voz no chat
      #   maintenance_mode        → aviso de manutenção para quem não é admin
      #   kyc_ai_auto_approve_threshold → IA só aprova sozinha acima disso
      #   min_ios/android_version → guardado para o app nativo (/configurations/native.json)
      class AppSettingsController < BaseController
        NUMERIC = %w[map_radius_m free_messages_per_day max_photos stories_hours kyc_documents_retention_days].freeze
        BOOLEAN = %w[stories_enabled mimos_enabled wallet_enabled city_search_enabled voice_messages_enabled maintenance_mode].freeze

        def show
          render json: { settings: settings_json }
        end

        def update
          incoming = params.require(:settings).permit!.to_h
          changes = {}
          NUMERIC.each { |key| changes[key] = incoming[key].to_i if incoming.key?(key) }
          BOOLEAN.each { |key| changes[key] = ActiveModel::Type::Boolean.new.cast(incoming[key]) == true if incoming.key?(key) }
          %w[min_ios_version min_android_version].each { |key| changes[key] = incoming[key].to_s.strip if incoming.key?(key) }
          if incoming.key?("kyc_ai_auto_approve_threshold")
            changes["kyc_ai_auto_approve_threshold"] = incoming["kyc_ai_auto_approve_threshold"].to_f.clamp(0.0, 1.0)
          end

          errors = []
          errors << "O raio do mapa precisa ficar entre 50 e 5.000 metros." if changes["map_radius_m"] && !changes["map_radius_m"].between?(50, 5000)
          errors << "Mensagens do Free precisam ser 0 ou mais." if changes["free_messages_per_day"]&.negative?
          errors << "Fotos no perfil: de 1 a 12." if changes["max_photos"] && !changes["max_photos"].between?(1, 12)
          errors << "Duração do story: de 1 a 168 horas." if changes["stories_hours"] && !changes["stories_hours"].between?(1, 168)
          if changes["kyc_documents_retention_days"] && !changes["kyc_documents_retention_days"].between?(1, 30)
            errors << "Prazo dos documentos da verificação: de 1 a 30 dias."
          end
          likes = incoming.key?("free_likes_per_day") ? incoming["free_likes_per_day"].to_i : nil
          errors << "Ois do Free precisam ser 1 ou mais." if likes && likes < 1
          return render(json: { error: errors.to_sentence }, status: :unprocessable_entity) if errors.any?

          AppConfig.update_app_settings!(changes)
          update_free_likes!(likes) if likes
          audit!("settings_updated", 0, changes: changes.merge(likes ? { "free_likes_per_day" => likes } : {}))
          render json: { settings: settings_json }
        end

        private

        # As chaves photo_filter_* ficam na tela Fotos (Api::V1::Admin::PhotosController)
        def settings_json
          AppConfig.app_settings.except("free_likes_per_window").reject { |k, _| k.start_with?("photo_filter_") }.merge("free_likes_per_day" => free_likes)
        end

        # Curtidas do Free: o limite que vale é o do plano (a cada 5 h)
        def free_likes
          plan = AdminMetrics.free_plan
          (plan&.features || {}).with_indifferent_access[:likes_right_limit].presence&.to_i || AppConfig.app(:free_likes_per_window).to_i
        end

        def update_free_likes!(value)
          plan = AdminMetrics.free_plan
          return unless plan

          plan.update!(features: (plan.features || {}).merge("likes_right_limit" => value))
        end
      end
    end
  end
end
