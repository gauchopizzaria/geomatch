module Api
  module V1
    module Admin
      # GET /api/v1/admin/devices — itens 2 e 6 do painel do ADM 2:
      #   - a escolha de localização guardada no GeoMatch (share_location + autorização de
      #     segundo plano em user_consents), em totais
      #   - a permissão que o celular informou ao abrir (AppState), por aparelho
      #   - as versões do app em uso, para decidir a versão mínima
      class DevicesController < BaseController
        def index
          render json: { choices: choices, device: device_permissions, versions: versions, reported: AppState.available? }
        end

        private

        def users
          User.where(banned_at: nil)
        end

        def choices
          background_ids = UserConsent.available? ? UserConsent.granted_user_ids("background_location") : User.none.select(:id)
          on = users.where(share_location: true)
          counts = {
            "undecided"  => users.where(share_location: nil).count,
            "off"        => users.where(share_location: false).count,
            "background" => on.where(id: background_ids).count
          }
          counts["foreground"] = on.count - counts["background"]
          AppState::CHOICE_LABELS.map { |key, label| { key: key, label: label, count: counts[key].to_i } }
        end

        def device_permissions
          return [] unless AppState.available?

          rows = users.where.not(app_platform: nil).group(:app_platform, :device_location_permission).count
          AppState::PLATFORMS.map do |platform|
            per = rows.select { |(p, _), _| p == platform }.transform_keys { |(_, perm)| perm || "unknown" }
            { platform: platform, label: AppState::PLATFORM_LABELS[platform], total: per.values.sum,
              permissions: AppState::PERMISSION_LABELS.map { |key, label| { key: key, label: label, count: per[key].to_i } } }
          end
        end

        def versions
          return [] unless AppState.available?

          users.where(app_platform: %w[ios android]).where(app_state_at: 30.days.ago..)
               .group(:app_platform, :app_version).count
               .map { |(platform, version), count| { platform: platform, label: AppState::PLATFORM_LABELS[platform], version: version || "não informada", count: count } }
               .sort_by { |v| [ v[:platform], -v[:count] ] }
               .first(20)
        end
      end
    end
  end
end
