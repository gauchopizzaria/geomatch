module Api
  module V1
    module Admin
      # Herda toda a autenticação JWT de V1::BaseController.
      # Adiciona a camada de autorização: apenas usuários admin passam.
      # Também reúne o que as rotas da Central de administração (public/admin/index.html,
      # fonte em admin_central/) usam em comum: auditoria, paginação e formatos.
      class BaseController < Api::V1::BaseController
        include Pundit::Authorization

        before_action :require_admin!
        before_action :require_admin_session!
        before_action :authorize_area!

        # Tela da Central que cada controller serve (item 9: papéis da equipe).
        # Controller fora da lista: só dono e administradores antigos.
        AREA_OF = {
          "stats" => :overview, "activity" => :overview,
          "live_map" => :map, "heatmap" => :map,
          "users" => :users, "devices" => :users, "cities" => :cities,
          "analytics" => :growth, "funnel" => :growth, "feature_adoption" => :growth, "insights" => :growth,
          "engagement" => :engagement,
          "revenue" => :revenue, "mimos" => :mimos,
          "wallet" => :wallet, "payouts" => :wallet, "withdrawals" => :wallet,
          "plans" => :plans, "settings" => :plans, "tiers" => :tiers, "coupons" => :coupons, "ads" => :ads, "vouchers" => :vouchers,
          "visits" => :visits, "site" => :siteedit,
          "moderation" => :kyc, "reports" => :reports, "stories" => :stories, "safety" => :safety, "photos" => :photos,
          "market_report" => :market, "broadcasts" => :broadcast, "prompts" => :prompts,
          "app_settings" => :settings, "logs" => :logs, "performance" => :system, "team" => :team
        }.freeze

        rescue_from Pundit::NotAuthorizedError do
          render json: { error: "Seu papel na equipe não abre esta área.", forbidden_area: true }, status: :forbidden
        end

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

        # Só o acesso da entrada da Central (12 horas, AdminSessionsController) abre
        # /api/v1/admin. Depois que o SQL do código no celular rodar, acesso sem código
        # também deixa de valer.
        def require_admin_session!
          ok = @jwt_payload && @jwt_payload[:scope] == "admin" &&
               (@jwt_payload[:mfa] == true || !AdminMfaCredential.available?)
          return if ok

          render json: { error: "Entre de novo na Central.", relogin: true }, status: :unauthorized
        end

        def pundit_user
          current_api_user
        end

        def authorize_area!
          area = AREA_OF.fetch(controller_name, :team)
          authorize area, :access?, policy_class: AdminAreaPolicy
        end

        def require_owner!
          authorize :team, :owner_only?, policy_class: AdminAreaPolicy
        end

        def can_area?(area)
          AdminRoles.can?(current_api_user, area)
        end

        # Motivo do banimento (item 10): um dos motivos da lista ou um texto curto
        def ban_reason_param
          reason = params[:reason].to_s.strip.first(200)
          reason.presence
        end

        # Situação da conta banida: motivo, saldo e quanto falta das 48 horas para sacar
        def ban_json(user)
          deadline = user.ban_withdraw_deadline
          balance = user.ban_balance_cents
          { reason: user.ban_reason, banned_at: user.banned_at&.iso8601, balance_cents: balance,
            deadline: (deadline&.iso8601 if balance.positive?),
            hours_left: (balance.positive? && deadline ? [ ((deadline - Time.current) / 3600.0).ceil, 0 ].max : 0),
            can_withdraw: user.ban_withdraw_window? }
        end

        def money_label(cents)
          cents.nil? ? "—" : Money.new(cents.to_i, "BRL").format
        end

        # Aviso ao dono quando um preço muda (item 8)
        def alert_price_change!(what, from, to)
          return if from.to_s == to.to_s

          AdminSecurityAlert.notify(:price_changed, about: current_api_user, details: { o_que: what, de: from, para: to })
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
          user.online? # User::ONLINE_WINDOW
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
