module Api
  module V1
    module Admin
      # Herda toda a autenticação JWT de V1::BaseController.
      # Adiciona a camada de autorização: apenas usuários admin passam.
      # Também reúne o que as rotas da Central de administração (public/admin/index.html,
      # fonte em admin_central/) usam em comum: auditoria, paginação e formatos.
      class BaseController < Api::V1::BaseController
        before_action :require_admin!

        # A Central fala "male/female/non_binary"; o banco guarda os rótulos do app
        GENDER_TO_DB = { "male" => "Homem", "female" => "Mulher", "non_binary" => "Não Binário" }.freeze
        GENDER_FROM_DB = {
          "homem" => "male", "masculino" => "male", "male" => "male",
          "mulher" => "female", "feminino" => "female", "female" => "female",
          "não binário" => "non_binary", "nao binario" => "non_binary", "não-binário" => "non_binary", "non_binary" => "non_binary"
        }.freeze

        private

        def require_admin!
          unless current_api_user&.admin?
            render json: {
              error:  "Acesso negado.",
              detail: "Esta área é restrita a administradores."
            }, status: :forbidden
          end
        end

        # Toda ação de escrita da Central fica em admin_logs. target_id é bigint: alvos com
        # UUID (saques, mimos) gravam 0 e o id vai em details.target_uuid.
        def audit!(action, target, details = {})
          id = target.respond_to?(:id) ? target.id : target
          numeric = id.is_a?(Integer) || id.to_s.match?(/\A\d+\z/)
          AdminLog.create!(
            admin_id:    current_api_user.id,
            action:      action,
            target_type: target.respond_to?(:id) ? target.class.name : "System",
            target_id:   numeric ? id.to_i : 0,
            details:     numeric ? details : details.merge(target_uuid: id.to_s)
          )
        rescue StandardError => e
          Rails.logger.error "[AdminLog] Não gravou #{action}: #{e.class}: #{e.message}"
        end

        def page_param
          [ params[:page].to_i, 1 ].max
        end

        # → [registros da página, { current_page:, total_pages:, total_count: }]
        def paginate(scope, per: 20)
          total = scope.count
          total = total.size if total.is_a?(Hash) # count com group
          page  = page_param
          [ scope.offset((page - 1) * per).limit(per),
            { current_page: page, total_pages: [ (total / per.to_f).ceil, 1 ].max, total_count: total } ]
        end

        def gender_key(value)
          GENDER_FROM_DB[value.to_s.downcase.strip] || (value.present? ? "Não informado" : "Não informado")
        end

        def gender_db(value)
          GENDER_TO_DB[value.to_s] || value
        end

        def avatar_for(user)
          user.has_real_avatar? ? user.avatar_url : nil
        rescue StandardError
          nil
        end

        def user_lite(user)
          return nil unless user

          { id: user.id, name: user.display_name, email: user.email, avatar_url: avatar_for(user),
            verified: user.verified? == true, created_at: user.created_at&.iso8601, city: user.city }
        end

        def first_name(user)
          user&.display_name.to_s.split.first || "Alguém"
        end

        def online?(user)
          user.last_seen_at.present? && user.last_seen_at > 5.minutes.ago
        end

        def days_param(default = 30, max: 365)
          days = params[:days].to_i
          days.positive? ? [ days, max ].min : default
        end

        def pct(part, total, digits = 1)
          total.to_f.positive? ? (part.to_f / total * 100).round(digits) : 0.0
        end

        def render_errors(record, status: :unprocessable_entity)
          render json: { error: record.errors.full_messages.to_sentence, details: record.errors.full_messages }, status: status
        end
      end
    end
  end
end
