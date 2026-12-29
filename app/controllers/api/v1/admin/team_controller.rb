module Api
  module V1
    module Admin
      # Quem acessa a Central (item 9 do documento do painel).
      #   GET    /api/v1/admin/team          — lista, papéis e se já ativou o código no celular
      #   POST   /api/v1/admin/team          — convidar (só o dono): conta GeoMatch que já existe
      #   PATCH  /api/v1/admin/team/:id      — mudar o papel (só o dono)
      #   DELETE /api/v1/admin/team/:id      — remover o acesso (só o dono), vale na hora
      # Tudo fica na Auditoria.
      class TeamController < BaseController
        before_action :require_owner!, only: %i[create update destroy]
        before_action -> { AdminRoles.pin_owner! }, only: %i[create update destroy]
        before_action :find_member, only: %i[update destroy]

        def index
          admins = User.where(admin: true).order(:id).to_a
          mfa = mfa_map(admins)
          last_logins = AdminLog.where(admin_id: admins.map(&:id), action: "admin_login").group(:admin_id).maximum(:created_at)
          render json: {
            team: admins.map { |user| member_json(user, mfa, last_logins) },
            roles: AdminRoles::ROLES.except("owner"),
            role_areas: AdminRoles::ROLE_AREAS,
            roles_supported: AdminRoles.role_supported?,
            mfa_available: AdminMfaCredential.available?,
            me_owner: AdminRoles.owner?(current_api_user)
          }
        end

        def create
          email = params.dig(:member, :email).to_s.strip.downcase
          role = params.dig(:member, :role).to_s
          user = User.find_by("LOWER(email) = ?", email)
          return render(json: { error: "Essa pessoa precisa ter uma conta no GeoMatch com esse e-mail." }, status: :unprocessable_entity) unless user
          return render(json: { error: "Essa conta já é administradora." }, status: :unprocessable_entity) if user.admin?
          return render(json: { error: "Essa conta está banida." }, status: :unprocessable_entity) if user.banned?
          return invalid_role! unless valid_role?(role)

          attrs = { admin: true, updated_at: Time.current }
          attrs[:admin_role] = role if AdminRoles.role_supported?
          user.update_columns(attrs)
          audit!("admin_granted", user, email: user.email, papel: AdminRoles::ROLES[role], granted_by: current_api_user.email)
          render json: { member: member_json(user.reload, mfa_map([ user ]), {}) }, status: :created
        end

        def update
          role = params.dig(:member, :role).to_s
          return invalid_role! unless valid_role?(role)
          return render(json: { error: "Rode o SQL da migration 20261229120000 para usar os papéis." }, status: :unprocessable_entity) unless AdminRoles.role_supported?

          before = AdminRoles.label_for(@member)
          @member.update_columns(admin_role: role, updated_at: Time.current)
          audit!("admin_role", @member, email: @member.email, de: before, para: AdminRoles::ROLES[role])
          render json: { member: member_json(@member.reload, mfa_map([ @member ]), {}) }
        end

        # Tira o admin na hora: todo pedido da Central confere admin? (require_admin!),
        # então os acessos abertos em qualquer aparelho param no próximo clique.
        # A conta no app continua normal. O código no celular é apagado: se voltar,
        # ativa de novo.
        def destroy
          attrs = { admin: false, updated_at: Time.current }
          attrs[:admin_role] = nil if AdminRoles.role_supported?
          label = AdminRoles.label_for(@member)
          @member.update_columns(attrs)
          AdminMfaCredential.where(user_id: @member.id).delete_all if AdminMfaCredential.available?
          audit!("admin_removed", @member, email: @member.email, papel: label, removed_by: current_api_user.email)
          head :no_content
        end

        private

        def find_member
          @member = User.where(admin: true).find_by(id: params[:id])
          return render(json: { error: "Essa pessoa não está na equipe." }, status: :not_found) unless @member
          return render(json: { error: "Você não pode mudar o seu próprio acesso." }, status: :unprocessable_entity) if @member.id == current_api_user.id

          render(json: { error: "O acesso do dono não muda por aqui." }, status: :unprocessable_entity) if AdminRoles.owner?(@member)
        end

        def valid_role?(role)
          AdminRoles::ROLES.key?(role) && role != "owner"
        end

        def invalid_role!
          render json: { error: "Escolha o papel: Financeiro, Atendimento ou Conteúdo do site." }, status: :unprocessable_entity
        end

        def mfa_map(users)
          return {} unless AdminMfaCredential.available?

          AdminMfaCredential.where(user_id: users.map(&:id)).where.not(enabled_at: nil).pluck(:user_id).index_with(true)
        end

        def member_json(user, mfa, last_logins)
          { id: user.id, name: user.display_name, email: user.email, avatar_url: avatar_for(user),
            role: AdminRoles.role_of(user) || "admin", role_label: AdminRoles.label_for(user),
            last_seen_at: (last_logins[user.id] || user.last_seen_at)&.iso8601, mfa: mfa[user.id] == true }
        end
      end
    end
  end
end
