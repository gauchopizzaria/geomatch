require "rails_helper"

# Itens 2, 6 e 13 do documento do painel do ADM 2
RSpec.describe "Aparelho, versão do app e lista de usuários", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let!(:owner) { create(:user, admin: true, plan: free_plan) }
  let(:person) { create(:user, plan: free_plan, onboarding_completed: true, share_location: true) }

  def admin_headers(user)
    { "Authorization" => "Bearer #{JwtService.encode(sub: user.id, scope: 'admin', mfa: true)}", "Accept" => "application/json" }
  end

  def post_state(body)
    post "/app/estado", params: body.to_json, headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    response.parsed_body
  end

  describe "item 2: permissão de localização" do
    it "guarda o que o celular informou e a Central mostra junto com a escolha guardada" do
      sign_in person
      post_state(platform: "android", version: "2.4.1", permission: "always")
      expect(person.reload).to have_attributes(app_platform: "android", app_version: "2.4.1", device_location_permission: "always")

      get "/api/v1/admin/users/#{person.id}", headers: admin_headers(owner)
      expect(response.parsed_body["location"]).to include("choice" => "foreground", "device_permission_label" => "Sempre", "platform_label" => "Android")
      expect(response.parsed_body["devices"]).to be_an(Array)

      get "/api/v1/admin/devices", headers: admin_headers(owner)
      body = response.parsed_body
      expect(body["choices"].find { |c| c["key"] == "foreground" }["count"]).to be >= 1
      android = body["device"].find { |d| d["platform"] == "android" }
      expect(android["permissions"].find { |p| p["key"] == "always" }["count"]).to eq(1)
      expect(body["versions"]).to include(include("version" => "2.4.1"))
    end

    it "valor desconhecido vira 'unknown' e o navegador não apaga o que o app contou" do
      sign_in person
      post_state(platform: "ios", version: "abc", permission: "qualquer")
      expect(person.reload).to have_attributes(app_platform: "ios", app_version: nil, device_location_permission: "unknown")
      post_state(platform: "web", permission: "when_in_use")
      expect(person.reload.app_platform).to eq("ios")
    end
  end

  describe "item 6: versão mínima" do
    before { AppConfig.update_app_settings!("min_android_version" => "2.4.0", "latest_android_version" => "2.5.0") }

    it "abaixo da mínima: aviso obrigatório; abaixo da mais nova: aviso leve; em dia: nada" do
      expect(post_state(platform: "android", version: "2.3.9")["notice"]).to include("level" => "required")
      expect(post_state(platform: "android", version: "2.4.2")["notice"]).to include("level" => "soft")
      expect(post_state(platform: "android", version: "2.10.0")["notice"]).to be_nil
      expect(post_state(platform: "web", version: "1.0")["notice"]).to be_nil
    end

    it "app antigo que não conta a versão recebe só o aviso leve" do
      expect(post_state(platform: "android")["notice"]).to include("level" => "soft")
    end

    it "a Central só aceita versão com números" do
      patch "/api/v1/admin/app_settings", params: { settings: { min_ios_version: "dois" } }.to_json,
            headers: admin_headers(owner).merge("Content-Type" => "application/json")
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "item 13: lista de usuários" do
    before { person }

    it "só o dono baixa; sai sem e-mail e fica na Auditoria" do
      support = create(:user, admin: true, plan: free_plan, admin_role: "support")
      post "/api/v1/admin/users/export", headers: admin_headers(support)
      expect(response).to have_http_status(:forbidden)

      post "/api/v1/admin/users/export", params: { city: "" }.to_json, headers: admin_headers(owner).merge("Content-Type" => "application/json")
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(person.email)
      log = AdminLog.find_by(action: "users_exported")
      expect(log.details).to include("com_email" => false, "linhas" => User.count)
    end

    it "com e-mail pede motivo e o código do celular" do
      json = admin_headers(owner).merge("Content-Type" => "application/json")
      post "/api/v1/admin/users/export", params: { include_email: true, reason: "curto" }.to_json, headers: json
      expect(response).to have_http_status(:unprocessable_entity)

      credential = AdminMfaCredential.create!(user: owner, otp_secret: Totp.generate_secret, enabled_at: Time.current)
      post "/api/v1/admin/users/export", params: { include_email: true, reason: "Convite para o evento de sábado", code: "000000" }.to_json, headers: json
      expect(response).to have_http_status(:unprocessable_entity)

      post "/api/v1/admin/users/export", params: { include_email: true, reason: "Convite para o evento de sábado",
                                                   code: Totp.code_at(credential.otp_secret, Totp.step_at) }.to_json, headers: json
      expect(response.body).to include(person.email)
      expect(AdminLog.where(action: "users_exported").last.details).to include("com_email" => true, "motivo" => "Convite para o evento de sábado")
    end
  end
end
