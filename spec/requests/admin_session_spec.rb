require "rails_helper"

# Item 8 do documento do painel: porta da Central (senha + código, 12 horas, trava, avisos)
# Item 9: equipe (remover acesso, papéis, só o dono convida/remove)
RSpec.describe "Central · entrada e equipe", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:free_plan) { create(:plan, :free) }
  let!(:owner) { create(:user, admin: true, plan: free_plan, email: "samuel@geomatch.test", onboarding_completed: true) }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    allow(Rails).to receive(:cache).and_return(cache)
    allow(BulkPushSender).to receive(:new).and_return(instance_double(BulkPushSender, deliver: nil, close: nil))
    AdminMfaCredential.reset_availability!
  end

  def post_json(path, body, headers = {})
    post path, params: body.to_json, headers: { "Content-Type" => "application/json", "Accept" => "application/json" }.merge(headers)
    response.parsed_body
  end

  def admin_headers(user, mfa: true)
    { "Authorization" => "Bearer #{JwtService.encode(sub: user.id, scope: 'admin', mfa: mfa)}", "Accept" => "application/json" }
  end

  def enroll!(user, password: "password123")
    step1 = post_json("/api/v1/admin/session", email: user.email, password: password, device_id: "dev-1")
    expect(step1["step"]).to eq("otp_setup")
    code = Totp.code_at(step1["secret"], Totp.step_at)
    post_json("/api/v1/admin/session/otp", challenge: step1["challenge"], code: code, device_id: "dev-1")
  end

  describe "entrada" do
    it "pede o QR Code na primeira vez, depois o código, e dá um acesso de 12 horas só para a Central" do
      done = enroll!(owner)
      expect(response).to have_http_status(:ok)
      expect(done["backup_codes"].size).to eq(10)
      expect(done["expires_in"]).to eq(12.hours.to_i)
      expect(done["user"]).to include("owner" => true, "role" => "owner")

      payload = JwtService.decode(done["token"])
      expect(payload[:scope]).to eq("admin")
      expect(payload[:exp]).to be_within(60).of(12.hours.from_now.to_i)

      get "/api/v1/admin/me", headers: { "Authorization" => "Bearer #{done['token']}" }
      expect(response).to have_http_status(:ok)

      # Segunda vez: já pede o código direto
      travel 1.minute do
        step = post_json("/api/v1/admin/session", email: owner.email, password: "password123")
        expect(step["step"]).to eq("otp")
        secret = AdminMfaCredential.find_by(user: owner).otp_secret
        ok = post_json("/api/v1/admin/session/otp", challenge: step["challenge"], code: Totp.code_at(secret, Totp.step_at))
        expect(ok["token"]).to be_present
      end
    end

    it "não abre a Central com o token do app (30 dias) nem sem o código" do
      app_token = JwtService.encode(sub: owner.id)
      get "/api/v1/admin/stats", headers: { "Authorization" => "Bearer #{app_token}", "Accept" => "application/json" }
      expect(response).to have_http_status(:unauthorized)

      get "/api/v1/admin/stats", headers: admin_headers(owner, mfa: false)
      expect(response).to have_http_status(:unauthorized)

      get "/api/v1/admin/stats", headers: admin_headers(owner)
      expect(response).to have_http_status(:ok)
    end

    it "aceita um código de reserva uma única vez" do
      codes = enroll!(owner)["backup_codes"]
      step = post_json("/api/v1/admin/session", email: owner.email, password: "password123")
      expect(post_json("/api/v1/admin/session/otp", challenge: step["challenge"], code: codes.first)["used_backup_code"]).to be(true)

      step = post_json("/api/v1/admin/session", email: owner.email, password: "password123")
      post_json("/api/v1/admin/session/otp", challenge: step["challenge"], code: codes.first)
      expect(response).to have_http_status(:unauthorized)
    end

    it "trava depois de 5 senhas erradas, avisa o dono e não deixa entrar nem com a senha certa" do
      expect(AdminSecurityAlert).to receive(:notify).with(:login_locked, hash_including(about: owner)).and_call_original
      5.times { post_json("/api/v1/admin/session", email: owner.email, password: "errada") }
      expect(response).to have_http_status(:unauthorized)

      body = post_json("/api/v1/admin/session", email: owner.email, password: "password123")
      expect(response).to have_http_status(:too_many_requests)
      expect(body["locked"]).to be(true)
      expect(AdminLog.where(action: "login_locked", admin_id: owner.id)).to exist

      travel 16.minutes do
        post_json("/api/v1/admin/session", email: owner.email, password: "password123")
        expect(response).to have_http_status(:ok)
      end
    end

    it "conta código errado na mesma trava" do
      step1 = post_json("/api/v1/admin/session", email: owner.email, password: "password123")
      5.times { post_json("/api/v1/admin/session/otp", challenge: step1["challenge"], code: "000000") }
      expect(response).to have_http_status(:too_many_requests)
    end

    it "trava também o login do app e o do site" do
      user = create(:user, plan: free_plan, email: "ana@geomatch.test")
      5.times { post_json("/api/v1/login", email: user.email, password: "errada") }
      post_json("/api/v1/login", email: user.email, password: "password123")
      expect(response).to have_http_status(:too_many_requests)

      other = create(:user, plan: free_plan, email: "bia@geomatch.test")
      5.times { post "/users/sign_in", params: { user: { email: other.email, password: "errada" } } }
      post "/users/sign_in", params: { user: { email: other.email, password: "password123" } }
      expect(flash[:alert]).to eq(LoginThrottle::LOCKED_MESSAGE)
      expect(session["warden.user.user.key"]).to be_nil
    end

    it "responde igual para senha errada e para quem não é administrador" do
      user = create(:user, plan: free_plan)
      body = post_json("/api/v1/admin/session", email: user.email, password: "password123")
      expect(response).to have_http_status(:unauthorized)
      expect(body["error"]).to eq("E-mail ou senha incorretos.")
    end

    it "avisa o dono quando alguém entra por um aparelho novo, e só na primeira vez" do
      finance = create(:user, admin: true, plan: free_plan)
      finance.update_columns(admin_role: "finance")
      expect(AdminSecurityAlert).to receive(:notify).with(:new_device, hash_including(about: finance)).once
      enroll!(finance)
      step = post_json("/api/v1/admin/session", email: finance.email, password: "password123", device_id: "dev-1")
      travel 1.minute do
        secret = AdminMfaCredential.find_by(user: finance).otp_secret
        post_json("/api/v1/admin/session/otp", challenge: step["challenge"], code: Totp.code_at(secret, Totp.step_at), device_id: "dev-1")
      end
      expect(AdminLog.where(action: "admin_login", admin_id: finance.id).count).to eq(2)
    end

    it "entra só com a senha enquanto o SQL do código no celular não rodou" do
      allow(AdminMfaCredential).to receive(:available?).and_return(false)
      body = post_json("/api/v1/admin/session", email: owner.email, password: "password123")
      expect(body["mfa_unavailable"]).to be(true)
      get "/api/v1/admin/stats", headers: { "Authorization" => "Bearer #{body['token']}", "Accept" => "application/json" }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "equipe" do
    let!(:support) { create(:user, admin: true, plan: free_plan).tap { |u| u.update_columns(admin_role: "support") } }

    it "só o dono convida, muda papel e remove; remover vale na hora" do
      colleague = create(:user, plan: free_plan, email: "fin@geomatch.test")

      post_json("/api/v1/admin/team", { member: { email: colleague.email, role: "finance" } }, admin_headers(support))
      expect(response).to have_http_status(:forbidden)

      post_json("/api/v1/admin/team", { member: { email: colleague.email, role: "finance" } }, admin_headers(owner))
      expect(response).to have_http_status(:created)
      expect(colleague.reload).to have_attributes(admin: true, admin_role: "finance")

      patch "/api/v1/admin/team/#{colleague.id}", params: { member: { role: "support" } }, headers: admin_headers(owner)
      expect(colleague.reload.admin_role).to eq("support")

      get "/api/v1/admin/users", headers: admin_headers(colleague)
      expect(response).to have_http_status(:ok)

      delete "/api/v1/admin/team/#{colleague.id}", headers: admin_headers(owner)
      expect(response).to have_http_status(:no_content)
      get "/api/v1/admin/users", headers: admin_headers(colleague)
      expect(response).to have_http_status(:forbidden)
      expect(AdminLog.where(action: %w[admin_granted admin_role admin_removed]).count).to eq(3)
    end

    it "não deixa remover o dono nem a si mesmo" do
      delete "/api/v1/admin/team/#{owner.id}", headers: admin_headers(owner)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "cada papel só abre as suas telas, e a Visão geral esconde dinheiro de quem não é do financeiro" do
      get "/api/v1/admin/revenue", headers: admin_headers(support)
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/admin/reports", headers: admin_headers(support)
      expect(response).to have_http_status(:ok)

      get "/api/v1/admin/stats", headers: admin_headers(support)
      expect(response.parsed_body).not_to have_key("revenue")
      get "/api/v1/admin/stats", headers: admin_headers(owner)
      expect(response.parsed_body).to have_key("revenue")

      get "/api/v1/admin/me", headers: admin_headers(support)
      expect(response.parsed_body.dig("user", "areas")).to include("reports")
      expect(response.parsed_body.dig("user", "areas")).not_to include("revenue", "team")
    end
  end

  describe "telas antigas do admin (/admin/...)" do
    it "pedem o código do celular depois do login do site" do
      sign_in owner
      get "/admin/saques"
      expect(response).to redirect_to("/admin/verificar")

      credential = AdminMfaCredential.create!(user: owner, otp_secret: Totp.generate_secret, enabled_at: Time.current)
      post "/admin/verificar", params: { code: "000000" }
      expect(response).to have_http_status(:unprocessable_entity)

      post "/admin/verificar", params: { code: Totp.code_at(credential.otp_secret, Totp.step_at) }
      expect(response).to redirect_to("/admin/saques")
    end
  end
end
