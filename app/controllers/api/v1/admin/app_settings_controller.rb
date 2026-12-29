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
      #   min_ios/android_version → aviso OBRIGATÓRIO de atualização (AppState, item 6 do painel)
      #   latest_ios/android_version → aviso leve de atualização, que dá para fechar
      class AppSettingsController < BaseController
        NUMERIC = %w[map_radius_m free_messages_per_day max_photos stories_hours kyc_documents_retention_days].freeze
        BOOLEAN = %w[stories_enabled mimos_enabled wallet_enabled city_search_enabled voice_messages_enabled maintenance_mode].freeze

        def show
          render json: { settings: settings_json }
        end

        def update
          incoming = params.require(:settings).permit!.to_h
          changes = {}
          errors_version = []
          NUMERIC.each { |key| changes[key] = incoming[key].to_i if incoming.key?(key) }
          BOOLEAN.each { |key| changes[key] = ActiveModel::Type::Boolean.new.cast(incoming[key]) == true if incoming.key?(key) }
          %w[min_ios_version min_android_version latest_ios_version latest_android_version].each do |key|
            next unless incoming.key?(key)

            value = incoming[key].to_s.strip
            errors_version << key if value.present? && !value.match?(/\A\d+(\.\d+){0,3}\z/)
            changes[key] = value
          end
          if incoming.key?("kyc_ai_auto_approve_threshold")
            changes["kyc_ai_auto_approve_threshold"] = incoming["kyc_ai_auto_approve_threshold"].to_f.clamp(0.0, 1.0)
          end

          errors = []
          errors << "Versão do app: use números com ponto, como 2.4.1." if errors_version.any?
          if changes["map_radius_m"] && !changes["map_radius_m"].between?(AppConfig::MAP_RADIUS_MIN_M, AppConfig::MAP_RADIUS_MAX_M)
            errors << "O raio do mapa vai de #{AppConfig::MAP_RADIUS_MIN_M} a #{AppConfig::MAP_RADIUS_MAX_M} metros. " \
                      "#{AppConfig::MAP_RADIUS_MAX_M} m é o limite do sistema e o que a Política de Privacidade promete."
          end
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
          update_free_messages!(changes["free_messages_per_day"]) if changes.key?("free_messages_per_day")
          audit!("settings_updated", 0, changes: changes.merge(likes ? { "free_likes_per_day" => likes } : {}))
          render json: { settings: settings_json }
        end

        private

        # As chaves photo_filter_* ficam na tela Fotos (Api::V1::Admin::PhotosController)
        def settings_json
          settings = AppConfig.app_settings.except("free_likes_per_window").reject { |k, _| k.start_with?("photo_filter_", "ads_") }
          settings.merge("free_likes_per_day" => free_likes, "free_messages_per_day" => free_messages)
        end

        # Mensagens do Free: um lugar só, o plano Free (Plan#messages_limit, item 14 do painel).
        # Sem limite no plano (escolhido na tela "Free, Plus e Gold") aparece vazio.
        def free_messages
          plan = AdminMetrics.free_plan
          plan ? plan.messages_limit : AppConfig.app(:free_messages_per_day).to_i
        end

        def update_free_messages!(value)
          plan = AdminMetrics.free_plan
          return unless plan

          plan.update!(features: (plan.features || {}).merge("messages_per_24h" => value.to_i, "unlimited_messages" => false))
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
