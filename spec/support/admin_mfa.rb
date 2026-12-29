# Telas do admin em Rails pedem o código do celular depois do login (item 8 do painel,
# Admin::BaseController#require_admin_mfa!). Nos testes dessas telas: sign_in e depois
# pass_admin_mfa!(admin), que ativa o código e confere em /admin/verificar.
module AdminMfaHelpers
  def pass_admin_mfa!(user)
    credential = AdminMfaCredential.find_or_create_by!(user: user) do |c|
      c.otp_secret = Totp.generate_secret
      c.enabled_at = Time.current
    end
    post "/admin/verificar", params: { code: Totp.code_at(credential.otp_secret, Totp.step_at) }
  end
end

RSpec.configure do |config|
  config.include AdminMfaHelpers, type: :request
end
