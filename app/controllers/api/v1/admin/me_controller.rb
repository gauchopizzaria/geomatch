module Api
  module V1
    module Admin
      # GET /api/v1/admin/me — quem está na Central, o papel e as telas que pode abrir.
      # A Central chama ao abrir (o acesso fica guardado no navegador por até 12 horas).
      class MeController < BaseController
        skip_before_action :authorize_area!

        def show
          render json: { user: self.class.me_json(current_api_user), mfa: @jwt_payload[:mfa] == true,
                         mfa_unavailable: !AdminMfaCredential.available?,
                         expires_at: Time.at(@jwt_payload[:exp].to_i).iso8601 }
        end

        def self.me_json(user)
          { id: user.id, name: user.display_name, email: user.email, admin: true,
            role: AdminRoles.role_of(user) || "admin", role_label: AdminRoles.label_for(user),
            owner: AdminRoles.owner?(user), areas: AdminRoles.areas_for(user) }
        end
      end
    end
  end
end
