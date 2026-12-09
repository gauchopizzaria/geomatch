module Api
  module V1
    module Admin
      # Quem acessa a Central (GET/POST /api/v1/admin/team). Hoje há um papel só —
      # administrador, com acesso total; os papéis por área (moderação, financeiro,
      # analista) e a verificação em 2 etapas ainda não existem no backend.
      # Convidar = dar acesso de admin a uma conta GeoMatch que já existe.
      class TeamController < BaseController
        ROLES = { "owner" => "Dono", "admin" => "Administrador" }.freeze

        def index
          admins = User.where(admin: true).order(:id)
          owner_id = admins.first&.id
          render json: {
            team: admins.map do |user|
              { id: user.id, name: user.display_name, email: user.email, avatar_url: avatar_for(user),
                role: user.id == owner_id ? "owner" : "admin", last_seen_at: user.last_seen_at&.iso8601, mfa: false }
            end,
            roles: ROLES
          }
        end

        def create
          email = params.dig(:member, :email).to_s.strip.downcase
          user = User.find_by("LOWER(email) = ?", email)
          return render(json: { error: "Essa pessoa precisa ter uma conta no GeoMatch com esse e-mail." }, status: :unprocessable_entity) unless user
          return render(json: { error: "Essa conta já é administradora." }, status: :unprocessable_entity) if user.admin?
          return render(json: { error: "Essa conta está banida." }, status: :unprocessable_entity) if user.banned?

          user.update_columns(admin: true, updated_at: Time.current)
          audit!("admin_granted", user, email: user.email, granted_by: current_api_user.email)
          render json: { member: { id: user.id, name: user.display_name, email: user.email, role: "admin", last_seen_at: user.last_seen_at&.iso8601, mfa: false } }, status: :created
        end
      end
    end
  end
end
