require "rails_helper"

RSpec.describe "Wallets", type: :request do
  let(:user) { create(:user, onboarding_completed: true) }

  # Os clientes reais (wallet_controller.js e o app nativo) sempre pedem JSON —
  # sem isso o ApplicationController trata o request como HTML.
  let(:json_headers) { { "ACCEPT" => "application/json" } }

  def deposit(paid_at: nil, state: "created", amount_cents: 5_000)
    Payment.create!(
      user: user,
      payment_type: "wallet_deposit",
      deposit_amount_cents: amount_cents,
      state: state,
      paid_at: paid_at
    )
  end

  describe "GET /wallet" do
    it "requires authentication" do
      get "/wallet", headers: json_headers
      expect(response).to have_http_status(:unauthorized)
    end

    it "returns the balance" do
      sign_in user, scope: :user
      user.create_wallet!(balance_cents: 4_200)

      get "/wallet", headers: json_headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["balance_cents"]).to eq(4_200)
    end

    # O ponto central da correção: abrir a carteira já concilia contra o Mercado
    # Pago. Sem isso o saldo só subia se o webhook chegasse — e ele pode nunca chegar.
    it "credits an uncredited deposit before answering" do
      sign_in user, scope: :user
      pending_deposit = deposit(state: "pending")

      allow(WalletDepositService).to receive(:sync!) do |p|
        p.user.wallet.update!(balance_cents: 500)
      end
      user.create_wallet!(balance_cents: 0)

      get "/wallet", headers: json_headers

      expect(WalletDepositService).to have_received(:sync!).with(pending_deposit)
      expect(response.parsed_body["balance_cents"]).to eq(500)
    end

    it "does not call Mercado Pago when there is nothing pending" do
      sign_in user, scope: :user
      user.create_wallet!(balance_cents: 4_200)
      allow(WalletDepositService).to receive(:sync!)

      get "/wallet", headers: json_headers

      expect(WalletDepositService).not_to have_received(:sync!)
    end

    # Saldo é dado vivo — um 304 servindo corpo antigo mostraria R$ 0,00 depois
    # de o depósito já ter sido creditado.
    it "forbids caching the balance" do
      sign_in user, scope: :user
      user.create_wallet!(balance_cents: 4_200)

      get "/wallet", headers: json_headers

      expect(response.headers["Cache-Control"]).to include("no-store")
    end
  end

  describe "GET /wallet/transactions" do
    before { sign_in user, scope: :user }

    # Sem esta linha o saldo subia sem nenhuma contrapartida no histórico e o
    # usuário não tinha como conferir se o PIX que pagou virou saldo.
    it "lists credited deposits in the statement" do
      deposit(paid_at: Time.current, state: "approved", amount_cents: 5_000)

      get "/wallet/transactions", headers: json_headers

      entry = response.parsed_body["transactions"].find { |t| t["type"] == "deposit" }
      expect(entry).to be_present
      expect(entry["amount_cents"]).to eq(5_000)
      expect(entry["description"]).to eq("Saldo adicionado") # sem nome de banco
    end

    it "omits deposits that were not credited yet" do
      deposit(state: "pending")

      get "/wallet/transactions", headers: json_headers

      expect(response.parsed_body["transactions"]).to be_empty
    end

    # Etiqueta colorida do histórico: texto + cor por etapa, e o tipo da chave (sem a chave nem o banco)
    it "dá a etapa de cada saque com texto e cor" do
      user.create_wallet!(balance_cents: 200_000)
      make = ->(type, **attrs) { user.withdrawal_requests.create!(amount_cents: 1_000, pix_key: "x", pix_key_type: type, **attrs) }
      pending  = make.("phone")
      approved = make.("cpf", status: "approved")
      sent     = make.("email", status: "approved", payout_external_id: "abc", payout_status: "pending")
      paid     = make.("random", status: "paid")
      returned = make.("phone", status: "rejected", payout_status: "returned")
      rejected = make.("phone", status: "rejected")

      get "/wallet/transactions", headers: json_headers

      by_id = response.parsed_body["transactions"].index_by { |t| t["id"] }
      stage = ->(wr) { by_id.fetch(wr.id).values_at("status_label", "status_tone", "detail") }
      expect(stage.(pending)).to eq([ "Aguardando aprovação", "waiting", "chave celular" ])
      expect(stage.(approved)).to eq([ "Em processamento", "progress", "chave CPF" ])
      expect(stage.(sent)).to eq([ "Pix enviado", "sent", "chave e-mail" ])
      expect(stage.(paid)).to eq([ "Saque concluído", "done", "chave aleatória" ])
      expect(stage.(returned)).to eq([ "Devolvido ao saldo", "back", "chave celular" ])
      expect(stage.(rejected)).to eq([ "Recusado · valor devolvido", "back", "chave celular" ])
      expect(response.body).not_to match(/Mercado Pago|Inter\b|Nubank/)
    end
  end

  describe "POST /wallet/reconcile" do
    before { sign_in user, scope: :user }

    it "syncs the user's uncredited deposits and returns the fresh balance" do
      pending_deposit = deposit(state: "pending")

      allow(WalletDepositService).to receive(:sync!) do
        user.wallet.update!(balance_cents: 5_000)
      end

      user.create_wallet!(balance_cents: 0)

      post "/wallet/reconcile", headers: json_headers

      expect(WalletDepositService).to have_received(:sync!).with(pending_deposit)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["balance_cents"]).to eq(5_000)
      expect(response.parsed_body["reconciled"]).to eq(1)
    end

    it "never touches another user's deposits" do
      other = create(:user)
      Payment.create!(user: other, payment_type: "wallet_deposit", deposit_amount_cents: 9_900, state: "pending")

      allow(WalletDepositService).to receive(:sync!)

      post "/wallet/reconcile", headers: json_headers

      expect(WalletDepositService).not_to have_received(:sync!)
      expect(response.parsed_body["reconciled"]).to eq(0)
    end

    it "still answers with the balance when Mercado Pago is unreachable" do
      deposit(state: "pending")
      user.create_wallet!(balance_cents: 700)
      allow(WalletDepositService).to receive(:sync!).and_raise(StandardError, "MP fora do ar")

      post "/wallet/reconcile", headers: json_headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["balance_cents"]).to eq(700)
    end
  end

  describe "POST /wallet/withdraw" do
    let(:user) { create(:user, onboarding_completed: true, username: "Samuel Santiago", password: "segredo123", password_confirmation: "segredo123") }

    before do
      sign_in user, scope: :user
      user.create_wallet!(balance_cents: 50_000)
    end

    def withdraw(**params)
      post "/wallet/withdraw", params: { amount_cents: 30_000, pix_key: "samuel@email.com", pix_key_type: "email",
                                         holder_name: "Samuel Santiago Silva", holder_cpf: "529.982.247-25",
                                         password: "segredo123" }.merge(params), headers: json_headers
    end

    it "pede a senha do login e cria o pedido com o titular" do
      withdraw(password: "")
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include("code" => "password_required")

      withdraw(password: "errada")
      expect(response.parsed_body).to include("code" => "password_invalid", "error" => "senha incorreta")

      withdraw
      expect(response).to have_http_status(:created)
      expect(user.withdrawal_requests.last).to have_attributes(pix_key: "samuel@email.com", holder_name: "Samuel Santiago Silva")
    end

    it "nome diferente do perfil é recusado" do
      withdraw(holder_name: "Joana Souza")
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["error"]).to include("mesmo do seu perfil (Samuel)")
    end

    it "conta só com Google não tem senha própria: segue sem senha" do
      user.update_columns(provider: "google_oauth2", uid: "123")
      withdraw(password: nil)
      expect(response).to have_http_status(:created)
    end
  end
end
