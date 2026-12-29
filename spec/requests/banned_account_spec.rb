require "rails_helper"

# Item 10 do documento do painel: conta banida com dinheiro na carteira
RSpec.describe "Conta banida com saldo", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:free_plan) { create(:plan, :free) }
  let(:admin) { create(:user, admin: true, plan: free_plan) }
  let(:admin_headers) { { "Authorization" => "Bearer #{JwtService.encode(sub: admin.id, scope: 'admin', mfa: true)}", "Accept" => "application/json" } }
  let(:person) { create(:user, plan: free_plan, onboarding_completed: true, latitude: -12.97, longitude: -38.5) }

  before do
    allow(ActionCable.server).to receive(:broadcast)
    allow(BulkPushSender).to receive(:new).and_return(instance_double(BulkPushSender, deliver: nil, close: nil))
  end

  def give_balance(user, cents)
    create(:user_wallet, user: user, balance_cents: cents, pending_withdrawal_cents: 0, balance_currency: "BRL",
                         lifetime_earned_cents: cents, lifetime_withdrawn_cents: 0)
  end

  def ban!(user, reason: "Golpe")
    patch "/api/v1/admin/users/#{user.id}/ban", params: { reason: reason }, headers: admin_headers
  end

  it "exige o motivo, avisa a pessoa e guarda tudo na Auditoria sem mexer no saldo" do
    wallet = give_balance(person, 12_400)

    patch "/api/v1/admin/users/#{person.id}/ban", headers: admin_headers
    expect(response).to have_http_status(:unprocessable_entity)

    expect { ban!(person) }.to have_enqueued_job(BanNoticeJob).with(person.id, "Golpe")
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig("ban", "hours_left")).to eq(48)
    expect(wallet.reload.balance_cents).to eq(12_400)
    expect(person.reload.latitude).to be_nil
    expect(person.ban_reason).to eq("Golpe")
    expect(AdminLog.find_by(action: "ban_user").details).to include("reason" => "Golpe", "saldo_cents" => 12_400)
  end

  it "manda e-mail com motivo, saldo e prazo" do
    give_balance(person, 5_000)
    ban!(person)
    mail = UserMailer.account_banned(person.id, "Golpe")
    expect(mail.subject).to eq("Sua conta no GeoMatch foi suspensa")
    expect(mail.text_part.body.to_s).to include("Golpe", "R$ 50,00", "sacar")
  end

  it "por 48 horas entra só para sacar; o resto do app fica bloqueado" do
    give_balance(person, 8_000)
    ban!(person)

    sign_in person.reload
    get "/discover_3d"
    expect(response).to redirect_to("/conta/suspensa")

    get "/conta/suspensa"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Golpe", "R$ 80,00", "Sacar meu saldo")

    get "/carteira/sacar"
    expect(response).to have_http_status(:ok)

    get "/matches", headers: { "Accept" => "application/json" }
    expect(response).to have_http_status(:forbidden)

    # A API do app não serve conta banida
    get "/api/v1/matches", headers: { "Authorization" => "Bearer #{JwtService.encode(sub: person.id)}" }
    expect(response).to have_http_status(:forbidden)
  end

  it "depois das 48 horas não entra mais, e o saldo continua guardado" do
    wallet = give_balance(person, 8_000)
    ban!(person)

    travel 49.hours do
      expect(person.reload.active_for_authentication?).to be(false)
      expect(wallet.reload.balance_cents).to eq(8_000)

      get "/api/v1/admin/wallet/banned", headers: admin_headers
      account = response.parsed_body["accounts"].first
      expect(account["id"]).to eq(person.id)
      expect(account.dig("ban", "hours_left")).to eq(0)
      expect(account.dig("ban", "can_withdraw")).to be(false)
    end
  end

  it "sem saldo, o login fecha na hora como antes" do
    ban!(person, reason: "Perfil falso")
    expect(person.reload.active_for_authentication?).to be(false)
  end

  it "reativar a conta devolve o acesso normal" do
    give_balance(person, 1_000)
    ban!(person)
    patch "/api/v1/admin/users/#{person.id}/ban", headers: admin_headers
    expect(person.reload.banned?).to be(false)
    sign_in person.reload
    get "/conta/suspensa"
    expect(response).to redirect_to(root_path)
  end
end
