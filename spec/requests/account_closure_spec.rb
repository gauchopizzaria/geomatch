require "rails_helper"

# Passo 10 das correções LGPD: encerrar conta sem perder dinheiro nem registros.
RSpec.describe "Encerrar conta", type: :request do
  include ActiveJob::TestHelper

  let!(:free) { create(:plan, :free) }
  let(:gold)  { create(:plan, code: "gold", name: "Gold", price_cents: 4799) }
  let(:user)  { create(:user, onboarding_completed: true, username: "Samuel Santiago", plan: free) }
  let(:other) { create(:user, onboarding_completed: true, username: "Clara Souza", plan: free) }
  let(:json)  { { "ACCEPT" => "application/json" } }

  def mimo(sender:, receiver:, status: "completed", created_at: 5.days.ago)
    MimoTransaction.create!(sender: sender, receiver: receiver, item_label: "rosa", tier: "simples",
                            price_cents: 290, receiver_value_cents: 255, status: status, created_at: created_at)
  end

  describe "DELETE /users (bloqueios)" do
    before { sign_in user, scope: :user }

    it "com saldo na carteira, não apaga e avisa oferecendo o saque" do
      user.create_wallet!(balance_cents: 1_000)

      expect { delete user_registration_path }.not_to change(User, :count)
      expect(response).to redirect_to(my_profile_path(encerrar: 1))
      expect(flash[:alert]).to include("R$ 10,00", "Saque via Pix")
      expect(user.reload.wallet.balance_cents).to eq(1_000)
    end

    it "pelo app (JSON) devolve 422 com os bloqueios e o link do saque" do
      user.create_wallet!(balance_cents: 1_000)

      delete user_registration_path, headers: json

      expect(response).to have_http_status(:unprocessable_entity)
      blocker = response.parsed_body["blockers"].first
      expect(blocker).to include("code" => "wallet_balance", "action_path" => "/carteira/sacar?encerrar=1")
    end

    it "com saque em andamento, espera o Pix cair" do
      user.create_wallet!(balance_cents: 1_000, pending_withdrawal_cents: 1_000)

      expect { delete user_registration_path }.not_to change(User, :count)
      expect(flash[:alert]).to include("saque de R$ 10,00 em andamento")
    end

    it "com Mimo recebido no prazo de liberação, avisa o prazo" do
      mimo(sender: other, receiver: user, created_at: 1.hour.ago)
      user.create_wallet!(balance_cents: 255)

      expect { delete user_registration_path }.not_to change(User, :count)
      expect(flash[:alert]).to include("prazo de liberação")
    end

    it "quem já enviou Mimos pagos encerra pelo suporte (o registro é de quem recebeu)" do
      sent = mimo(sender: user, receiver: other)

      expect { delete user_registration_path }.not_to change(User, :count)
      expect(flash[:alert]).to include("feito pelo suporte")
      expect(MimoTransaction.exists?(sent.id)).to be(true)
    end

    it "Mimo enviado e não pago não bloqueia" do
      mimo(sender: user, receiver: other, status: "pending")

      expect { delete user_registration_path }.to change(User, :count).by(-1)
    end
  end

  describe "DELETE /users (conta com conversas, Mimos, denúncias, saque e assinatura)" do
    let(:client) { instance_double(MercadoPago::SubscriptionClient) }

    before do
      allow(MercadoPago::SubscriptionClient).to receive(:new).and_return(client)
      sign_in user, scope: :user
    end

    it "apaga a conta, guarda o Mimo de quem enviou e agenda nova tentativa de cancelar a assinatura" do
      match = Match.create!(user: user, matched_user: other)
      match.messages.create!(sender: other, content: "Oi")
      received = mimo(sender: other, receiver: user)
      Report.create!(reporter: user, reported_user: other, category: "harassment", description: "Insistente")
      against = Report.create!(reporter: other, reported_user: user, category: "harassment", description: "Spam")
      wallet = user.create_wallet!(balance_cents: 30_000, lifetime_earned_cents: 30_000)
      user.withdrawal_requests.create!(amount_cents: 30_000, pix_key: "samuel@email.com", pix_key_type: "email", status: "paid")
      wallet.update!(balance_cents: 0, lifetime_withdrawn_cents: 30_000) # saque já pago
      user.subscriptions.create!(plan: gold, amount_cents: 4799, mp_preapproval_id: "pre-123", status: "authorized")
      allow(client).to receive(:update_preapproval)
        .and_raise(MercadoPago::SubscriptionClient::ProviderError.new("fora do ar", status: 503))

      expect { delete user_registration_path }.to change(User, :count).by(-1)
        .and have_enqueued_job(CancelPreapprovalJob).with("pre-123", user.id, "account_deleted")

      expect(received.reload.receiver_id).to be_nil
      expect(against.reload).to be_persisted
      expect(Match.exists?(match.id)).to be(false)

      sign_in other, scope: :user
      get "/wallet/transactions", headers: json
      sent_entry = response.parsed_body["transactions"].find { |t| t["type"] == "mimo_sent" }
      expect(sent_entry["description"]).to start_with("Mimo para conta encerrada")
    end

    it "assinatura cancelada na hora não agenda nova tentativa" do
      user.subscriptions.create!(plan: gold, amount_cents: 4799, mp_preapproval_id: "pre-ok", status: "authorized")
      allow(client).to receive(:update_preapproval).and_return({})

      expect { delete user_registration_path }.to change(User, :count).by(-1)
      expect(CancelPreapprovalJob).not_to have_been_enqueued
    end
  end

  describe "Meu Perfil" do
    before { sign_in user, scope: :user }

    it "diz que a assinatura no cartão será cancelada (não mais 'não renovam sozinhos')" do
      get my_profile_path

      expect(response.body).to include("A assinatura no cartão será cancelada e não haverá novas cobranças.")
      expect(response.body).not_to include("não renovam sozinhos")
      expect(response.body).not_to include("ds-blockers")
    end

    it "com saldo, a folha mostra o aviso e o botão de saque no lugar do formulário" do
      user.create_wallet!(balance_cents: 1_000)

      get my_profile_path

      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".ds-blockers").text).to include("R$ 10,00")
      expect(page.at_css(".ds-blockers-action")["href"]).to eq("/carteira/sacar?encerrar=1")
      expect(page.at_css("#ds-form")["hidden"]).not_to be_nil
    end
  end

  describe "saque para encerrar a conta" do
    let(:user) do
      create(:user, onboarding_completed: true, username: "Samuel Santiago", plan: free,
                    password: "segredo123", password_confirmation: "segredo123")
    end

    before do
      sign_in user, scope: :user
      user.create_wallet!(balance_cents: 1_000)
    end

    def withdraw(**params)
      post "/wallet/withdraw", params: { amount_cents: 1_000, pix_key: "samuel@email.com", pix_key_type: "email",
                                         holder_name: "Samuel Santiago Silva", holder_cpf: "529.982.247-25",
                                         password: "segredo123" }.merge(params), headers: json
    end

    it "libera abaixo do mínimo só com closing_account=1, o saldo inteiro e uma vez" do
      withdraw
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["error"]).to include("valor mínimo")

      withdraw(closing_account: "1", amount_cents: 500)
      expect(response.parsed_body["error"]).to include("saldo inteiro (R$ 10,00)")

      withdraw(closing_account: "1")
      expect(response).to have_http_status(:created)
      expect(user.withdrawal_requests.last.admin_notes).to eq(WithdrawalService::CLOSING_NOTE)

      user.wallet.update!(pending_withdrawal_cents: 0)
      withdraw(closing_account: "1")
      expect(response.parsed_body["error"]).to include("já foi solicitado")
    end

    it "a tela /carteira/sacar?encerrar=1 pede o saldo inteiro e manda closing_account" do
      get mimo_withdraw_page_path(encerrar: 1)

      root = Nokogiri::HTML(response.body).at_css("[data-controller=wallet]")
      expect(root["data-wallet-minimum-value"]).to eq("1000")
      expect(root["data-wallet-withdraw-url-value"]).to eq("/wallet/withdraw?closing_account=1")
      expect(response.body).to include("Saque para encerrar a conta")
    end
  end

  describe CancelPreapprovalJob do
    let(:client) { instance_double(MercadoPago::SubscriptionClient) }

    before { allow(MercadoPago::SubscriptionClient).to receive(:new).and_return(client) }

    it "já cancelada no Mercado Pago: não faz nada" do
      allow(client).to receive(:preapproval).and_return("status" => "cancelled")
      expect(client).not_to receive(:update_preapproval)

      described_class.perform_now("pre-1", 7, "account_deleted")
    end

    it "cancela quando ainda está ativa" do
      allow(client).to receive(:preapproval).and_return("status" => "authorized")
      expect(client).to receive(:update_preapproval).with("pre-1", status: "cancelled")

      described_class.perform_now("pre-1", 7, "account_deleted")
    end

    it "na última tentativa, desiste e manda o alerta ao suporte (sem dados pessoais)" do
      allow(client).to receive(:preapproval)
        .and_raise(MercadoPago::SubscriptionClient::ProviderError.new("fora do ar", status: 503))

      job = described_class.new("pre-1", 7, "account_deleted")
      (CancelPreapprovalJob::ATTEMPTS - 1).times { job.perform_now } # cada falha agenda outra tentativa

      expect { job.perform_now }.to have_enqueued_mail(AccountDeletionMailer, :subscription_cancel_failed)

      mail = AccountDeletionMailer.subscription_cancel_failed(preapproval_id: "pre-1", user_id: 7,
                                                              reason: "account_deleted", error: "x")
      expect(mail.to).to eq([ AccountDeletionMailer::SUPPORT_EMAIL ])
      expect(mail.body.encoded).to include("pre-1")
    end
  end

  describe "página pública /exclusao-de-conta" do
    def token_for(target, name: "Samuel Santiago", reason: "")
      AccountDeletionsController.verifier.generate(
        { "t" => target.generate_token_for(:account_deletion), "n" => name, "r" => reason },
        expires_in: 24.hours, purpose: :account_deletion
      )
    end

    it "visual do site novo: explica a confirmação por e-mail, razão social e um rodapé só" do
      get account_deletion_path
      page = Nokogiri::HTML(response.body)

      expect(page.css("h1").map { |h| h.text.squish }).to eq([ "Exclusão de conta" ])
      text = page.at_css(".gm-site.lview").text.squish
      expect(text).to include("Enviamos um link para o e-mail da conta. Depois que você confirmar, concluímos a exclusão em até 30 dias.",
                              "GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA", "CNPJ 64.653.020/0001-44")
      expect(text).not_to include("GeoMatch Tecnologia LTDA", "A equipe confirma o pedido")

      form = page.at_css("form.lform")
      expect(form["action"]).to eq(account_deletion_path)
      expect(form.css("[name]").map { |f| f["name"] }).to include("name", "email", "reason", "website")
      expect(form.at_css("input[type=checkbox][required]")).to be_present # "Entendi que a exclusão é definitiva"
      expect(page.css(".gm-site-footer").size).to eq(1)
    end

    it "manda o link de confirmação para o e-mail da conta, não para a equipe" do
      expect {
        post account_deletion_path, params: { name: "Samuel Santiago", email: user.email.upcase, reason: "" }
      }.to have_enqueued_mail(AccountDeletionMailer, :confirm_request)
      expect(AccountDeletionMailer).not_to receive(:request_deletion)
      expect(flash[:notice]).to include("Se existir uma conta com esse e-mail")
    end

    it "e-mail sem conta recebe a mesma resposta e nenhum e-mail sai" do
      expect {
        post account_deletion_path, params: { name: "Fulano Tal", email: "ninguem@example.com" }
      }.not_to have_enqueued_mail
      expect(flash[:notice]).to include("Se existir uma conta com esse e-mail")
    end

    it "o link mostra o botão; só o POST envia o pedido à equipe" do
      token = token_for(user, reason: "Conheci alguém")

      expect { get confirm_account_deletion_path(token: token) }.not_to have_enqueued_mail
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Confirmar exclusão da conta")
      confirm_page = Nokogiri::HTML(response.body)
      expect(confirm_page.at_css(".gm-site.lview form.lform input[name=token]")["value"]).to eq(token)
      expect(confirm_page.css(".gm-site-footer").size).to eq(1)

      expect {
        post confirm_account_deletion_path, params: { token: token }
      }.to have_enqueued_mail(AccountDeletionMailer, :request_deletion)
      expect(flash[:notice]).to include("Recebemos a confirmação")
    end

    it "link inválido, expirado ou de um e-mail que mudou não confirma" do
      token = token_for(user)
      user.update_columns(email: "novo@example.com")

      expect { post confirm_account_deletion_path, params: { token: token } }.not_to have_enqueued_mail
      expect(response).to redirect_to(account_deletion_path)
      expect(flash[:alert]).to include("inválido ou expirou")

      expect { post confirm_account_deletion_path, params: { token: "lixo" } }.not_to have_enqueued_mail
      expect(flash[:alert]).to include("inválido ou expirou")
    end

    it "o pedido para a equipe diz que a posse foi confirmada e lista o saldo a pagar" do
      user.create_wallet!(balance_cents: 1_000)
      mail = AccountDeletionMailer.request_deletion(name: "Samuel", email: user.email, reason: nil, user_id: user.id,
                                                    blockers: AccountClosure.blockers(user).map(&:message))

      expect(mail.body.encoded).to include("posse da conta foi confirmada", "R$ 10,00")
    end
  end
end
