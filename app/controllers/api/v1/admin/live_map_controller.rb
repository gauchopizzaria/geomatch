module Api
  module V1
    module Admin
      # GET /api/v1/admin/live_map
      # JSON leve: sem nomes ou fotos para o mapa carregar rápido.
      # Suporta filtros demográficos: gender, age_range, city, state, country
      #
      # Item 1 do painel: mostra só quem está no mapa AGORA, com a mesma regra do app
      # (User.on_map_now). ?recent=1 junta as posições antigas (até RECENT_DAYS), que a
      # Central pinta de cinza com "visto há…" e que não entram na conta de "no mapa agora".
      #
      # Posição APROXIMADA por padrão (User#approximate_coordinates, a mesma do mapa do
      # app). A exata só com ?exact=1&reason=<motivo> — fica registrada em admin_logs.
      class LiveMapController < BaseController
        MIN_REASON_LENGTH = 10
        RECENT_DAYS = 7

        def index
          @exact = ActiveModel::Type::Boolean.new.cast(params[:exact]) || false
          if @exact
            reason = params[:reason].to_s.squish
            if reason.length < MIN_REASON_LENGTH
              return render(json: { error: "Para ver a posição exata, informe o motivo (mínimo de #{MIN_REASON_LENGTH} letras)." },
                            status: :unprocessable_entity)
            end
            audit!("live_map_exact", 0, reason: reason.first(500),
                   filters: params.permit(:gender, :age_range, :city, :state, :country).to_h)
          end

          @recent = ActiveModel::Type::Boolean.new.cast(params[:recent]) || false
          @on_map_ids = filtered(User.on_map_now).pluck(:id).to_set
          base = @recent ? User.where(id: @on_map_ids.to_a).or(recent_scope) : User.where(id: @on_map_ids.to_a)
          @users = filtered(base.where.not(latitude: nil, longitude: nil))
            .select(:id, :latitude, :longitude, :last_seen_at, :last_location_updated_at, :invisible, :banned_at, :gender, :birthdate, :address)
            .limit(5000)
        end

        private

        # Posições antigas (cinza): até RECENT_DAYS, sem ocultos, banidos nem quem desligou a localização
        def recent_scope
          User.visible.sharing_location.where(banned_at: nil).where(last_location_updated_at: RECENT_DAYS.days.ago..)
        end

        def filtered(scope)
          # A Central manda male/female/non_binary; o banco guarda os rótulos do app ("Homem"...)
          if params[:gender].present?
            key = GENDER_FROM_DB[params[:gender].to_s.downcase] || params[:gender].to_s
            scope = scope.where("LOWER(users.gender) IN (?)", GENDER_FROM_DB.select { |_label, v| v == key }.keys)
          end
          scope = scope.where("address ILIKE ?", "%#{params[:city]}%")    if params[:city].present?
          scope = scope.where("address ILIKE ?", "%#{params[:state]}%")   if params[:state].present?
          scope = scope.where("address ILIKE ?", "%#{params[:country]}%") if params[:country].present?
          scope = apply_age_range(scope, params[:age_range])              if params[:age_range].present?
          scope
        end

        def apply_age_range(scope, range)
          case range
          when '18-25' then scope.filter_by_age(18, 25)
          when '26-35' then scope.filter_by_age(26, 35)
          when '36-45' then scope.filter_by_age(36, 45)
          when '46+'   then scope.filter_by_age(46, 120)
          else scope
          end
        end
      end
    end
  end
end
