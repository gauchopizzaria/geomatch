require "rails_helper"

# Assinatura mensal no cartão de crédito (Mercado Pago Assinaturas)
RSpec.describe "Assinatura no cartão", type: :request do
  let!(:free) { create(:plan, :free) }
  let(:gold)  { create(:plan, code: "gold", name: "Gold", price_cents: 4799) }
  let(:user)  { create(:user, onboarding_completed: true, plan: free) }
  let(:client) { instance_double(MercadoPago::SubscriptionClient) }

  before do
    allow(MercadoPago::SubscriptionClient).to receive(:new).and_return(client)
    ENV["APP_BASE_URL"] = "https://geomatchbr.com"
    sign_in user, scope: :user
  end

  after { ENV.delete("APP_BASE_URL") }

  it "Assinar: cria a assinatura e leva à página do Mercado Pago" do
    allow(client).to receive(:create_preapproval).and_return("id" => "pre-1", "init_point" => "https://www.mercadopago.com.br/subscriptions/checkout?preapproval_id=pre-1")

    post "/assinatura", params: { plan_id: gold.id }

    expect(response).to redirect_to("https://www.mercadopago.com.br/subscriptions/checkout?preapproval_id=pre-1")
    expect(user.subscriptions.sole).to have_attributes(plan: gold, status: "pending", mp_preapproval_id: "pre-1")
  end

  it "Mercado Pago fora do ar: volta para os planos com aviso" do
    allow(client).to receive(:create_preapproval).and_raise(MercadoPago::SubscriptionClient::ProviderError, "HTTP 500")

    post "/assinatura", params: { plan_id: gold.id }

    expect(response).to redirect_to("/plans")
    expect(flash[:alert]).to include("Não deu para abrir a assinatura")
  end

  it "sem login pede login" do
    sign_out user
    post "/assinatura", params: { plan_id: gold.id }
    expect(response).to redirect_to("/users/sign_in")
  end

  describe "retorno do Mercado Pago" do
    let!(:subscription) do
      user.subscriptions.create!(plan: gold, status: "pending", mp_preapproval_id: "pre-1", amount_cents: 4799, init_point: "https://mp/x")
    end

    it "autorizada e cobrada: plano liberado na hora (sem esperar o webhook)" do
      allow(client).to receive(:preapproval).and_return("id" => "pre-1", "status" => "authorized", "next_payment_date" => 1.month.from_now.iso8601)
      allow(client).to receive(:authorized_payments_for).and_return([
        { "id" => 1, "preapproval_id" => "pre-1", "debit_date" => Time.current.iso8601, "date_created" => Time.current.iso8601,
          "payment" => { "id" => 555, "status" => "approved" } }
      ])

      get "/assinatura/retorno", params: { preapproval_id: "pre-1" }

      expect(response).to redirect_to("/meu-perfil")
      expect(flash[:notice]).to eq("Assinatura do Gold ativa! A cobrança é feita todo mês no seu cartão.")
      expect(user.reload.plan).to eq(gold)
    end

    it "não concluída: avisa e nada muda" do
      allow(client).to receive(:preapproval).and_return("id" => "pre-1", "status" => "pending")
      allow(client).to receive(:authorized_payments_for).and_return([])

      get "/assinatura/retorno", params: { preapproval_id: "pre-1" }

      expect(flash[:alert]).to include("A assinatura não foi concluída")
      expect(user.reload.plan).to eq(free)
    end

    it "Mercado Pago sem responder: volta para o perfil (o webhook termina)" do
      allow(client).to receive(:preapproval).and_raise(MercadoPago::SubscriptionClient::ProviderError, "timeout")

      get "/assinatura/retorno", params: { preapproval_id: "pre-1" }

      expect(response).to redirect_to("/meu-perfil")
    end
  end

  describe "Meu Perfil" do
    it "assinatura ativa: 'Renova em' e o botão Cancelar assinatura; cancelar para as cobranças" do
      next_charge = 20.days.from_now
      subscription = user.subscriptions.create!(plan: gold, status: "authorized", mp_preapproval_id: "pre-1",
                                                amount_cents: 4799, next_payment_date: next_charge)
      user.update!(plan: gold, premium_until: next_charge)

      get "/meu-perfil"
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".me-plan-status").text).to eq("Renova em #{next_charge.strftime('%d/%m/%Y')} no cartão de crédito")
      form = page.at_css("form.me-plan-cancel-form")
      expect(form["action"]).to eq("/assinatura")
      expect(form["data-turbo-confirm"]).to include("Você não será mais cobrado", "até #{next_charge.strftime('%d/%m/%Y')}")

      expect(client).to receive(:update_preapproval).with("pre-1", status: "cancelled").and_return({})
      delete "/assinatura"

      expect(subscription.reload.status).to eq("cancelled")
      expect(flash[:notice]).to include("Assinatura cancelada", "até #{next_charge.strftime('%d/%m/%Y')}")
      expect(user.reload.plan).to eq(gold)

      get "/meu-perfil"
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".me-plan-status").text).to eq("Ativo até #{next_charge.strftime('%d/%m/%Y')}")
      expect(page.at_css("form.me-plan-cancel-form")).to be_nil
    end

    it "sem assinatura no cartão não mostra o botão" do
      get "/meu-perfil"
      expect(Nokogiri::HTML(response.body).at_css("form.me-plan-cancel-form")).to be_nil
    end
  end

  it "/plans: plano assinado mostra 'Assinatura ativa · renova em'" do
    user.subscriptions.create!(plan: gold, status: "authorized", mp_preapproval_id: "pre-1", amount_cents: 4799, next_payment_date: Date.new(2027, 1, 8))
    user.update!(plan: gold, premium_until: Date.new(2027, 1, 8))

    get "/plans"

    card = Nokogiri::HTML(response.body).at_css("#plano-gold")
    expect(card.at_css(".pl-cta").text).to eq("Assinatura ativa · renova em 08/01/2027")
  end

  it "apagar a conta cancela a cobrança no Mercado Pago" do
    user.subscriptions.create!(plan: gold, status: "authorized", mp_preapproval_id: "pre-1", amount_cents: 4799)
    expect(client).to receive(:update_preapproval).with("pre-1", status: "cancelled").and_return({})

    user.destroy!

    expect(Subscription.count).to eq(0)
  end

  it "banir cancela a cobrança no Mercado Pago" do
    subscription = user.subscriptions.create!(plan: gold, status: "authorized", mp_preapproval_id: "pre-1", amount_cents: 4799)
    expect(client).to receive(:update_preapproval).with("pre-1", status: "cancelled").and_return({})

    user.ban!

    expect(subscription.reload).to have_attributes(status: "cancelled", cancelled_by: "banned")
  end

  describe "ExpireSubscriptionsJob" do
    it "venceu com a assinatura ativa: espera a nova tentativa de cobrança; cancelada ou depois da folga, volta ao Free" do
      user.update!(plan: gold, premium_until: 1.day.ago)
      subscription = user.subscriptions.create!(plan: gold, status: "authorized", mp_preapproval_id: "pre-1", amount_cents: 4799)

      ExpireSubscriptionsJob.perform_now
      expect(user.reload.plan).to eq(gold)

      user.update!(premium_until: 8.days.ago)
      ExpireSubscriptionsJob.perform_now
      expect(user.reload.plan).to eq(free)

      user.update!(plan: gold, premium_until: 1.day.ago)
      subscription.update!(status: "cancelled")
      ExpireSubscriptionsJob.perform_now
      expect(user.reload.plan).to eq(free)
    end
  end

  it "webhook subscription_preapproval chega ao serviço da assinatura" do
    user.subscriptions.create!(plan: gold, status: "pending", mp_preapproval_id: "pre-1", amount_cents: 4799)
    allow(client).to receive(:preapproval).and_return("id" => "pre-1", "status" => "authorized")
    allow(client).to receive(:authorized_payments_for).and_return([])

    post "/webhooks/mercado_pago", params: { type: "subscription_preapproval", action: "updated", data: { id: "pre-1" } }.to_json,
                                   headers: { "CONTENT_TYPE" => "application/json" }

    expect(response).to have_http_status(:accepted)
    expect(WebhookEvent.last.status).to eq("processed")
    expect(user.subscriptions.sole.status).to eq("authorized")
  end
end
