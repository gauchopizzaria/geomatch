require "rails_helper"

RSpec.describe MercadoPago::SubscriptionService do
  let!(:free) { create(:plan, :free) }
  let(:gold)  { create(:plan, code: "gold", name: "Gold", price_cents: 4799) }
  let(:plus)  { create(:plan, code: "plus", name: "Plus", price_cents: 2990) }
  let(:user)  { create(:user, email: "samuel@example.com", plan: free) }
  let(:client) { instance_double(MercadoPago::SubscriptionClient) }
  let(:service) { described_class.new(client: client) }

  around do |example|
    original = ENV["APP_BASE_URL"]
    ENV["APP_BASE_URL"] = "https://geomatchbr.com"
    example.run
  ensure
    ENV["APP_BASE_URL"] = original
  end

  def preapproval(subscription, status: "authorized", next_payment: 1.month.from_now)
    { "id" => subscription.mp_preapproval_id, "status" => status, "next_payment_date" => next_payment&.iso8601,
      "payment_method_id" => "master", "external_reference" => "geomatch-subscription:#{subscription.id}" }
  end

  def charge(id:, payment_id:, status:, preapproval_id:, date: Time.current)
    { "id" => id, "preapproval_id" => preapproval_id, "status" => "processed", "transaction_amount" => 47.99,
      "debit_date" => date.iso8601, "date_created" => date.iso8601,
      "payment" => { "id" => payment_id, "status" => status, "status_detail" => "accredited" } }
  end

  def started(plan = gold)
    allow(client).to receive(:create_preapproval).and_return("id" => "pre-#{plan.code}", "init_point" => "https://mp/checkout/#{plan.code}")
    service.start!(user: user, plan: plan)
  end

  describe "#start!" do
    it "cria a assinatura mensal no Mercado Pago (cartão cadastrado na página dele) e guarda a página" do
      expect(client).to receive(:create_preapproval) do |body|
        expect(body).to include(reason: "GeoMatch Gold", payer_email: "samuel@example.com", status: "pending",
                                back_url: "https://geomatchbr.com/assinatura/retorno")
        expect(body[:auto_recurring]).to eq(frequency: 1, frequency_type: "months", transaction_amount: 47.99, currency_id: "BRL")
        expect(body[:external_reference]).to match(/\Ageomatch-subscription:[0-9a-f-]{36}\z/)
        { "id" => "pre-1", "init_point" => "https://www.mercadopago.com.br/subscriptions/checkout?preapproval_id=pre-1" }
      end

      subscription = service.start!(user: user, plan: gold)

      expect(subscription).to have_attributes(status: "pending", mp_preapproval_id: "pre-1", amount_cents: 4799,
                                              init_point: "https://www.mercadopago.com.br/subscriptions/checkout?preapproval_id=pre-1")
    end

    it "a assinatura pendente anterior (saiu da página do Mercado Pago) é cancelada" do
      old = started
      allow(client).to receive(:update_preapproval)

      started(plus)

      expect(client).to have_received(:update_preapproval).with("pre-gold", status: "cancelled")
      expect(old.reload).to have_attributes(status: "cancelled", cancelled_by: "replaced")
    end

    it "falha no Mercado Pago: a assinatura local fica cancelada e o erro sobe" do
      allow(client).to receive(:create_preapproval).and_raise(MercadoPago::SubscriptionClient::ProviderError, "HTTP 400")

      expect { service.start!(user: user, plan: gold) }.to raise_error(MercadoPago::SubscriptionClient::ProviderError)
      expect(user.subscriptions.last).to have_attributes(status: "cancelled", cancelled_by: "error")
    end

    it "plano gratuito não vira assinatura" do
      expect { service.start!(user: user, plan: free) }.to raise_error(described_class::Error)
    end
  end

  describe "#sync!" do
    it "autorizada com a 1ª cobrança aprovada: libera o Gold por 1 mês; a cobrança vira Payment" do
      subscription = started
      allow(client).to receive(:preapproval).and_return(preapproval(subscription))
      allow(client).to receive(:authorized_payments_for).and_return([ charge(id: 9001, payment_id: 555, status: "approved", preapproval_id: "pre-gold") ])

      service.sync!(subscription)

      expect(subscription.reload).to have_attributes(status: "authorized", payment_method_id: "master")
      expect(subscription.authorized_at).to be_present
      expect(subscription.last_charged_at).to be_present
      payment = subscription.payments.sole
      expect(payment).to have_attributes(payment_type: "subscription_charge", state: "approved", mercado_pago_payment_id: "555", plan: gold)
      expect(user.reload.plan).to eq(gold)
      expect(user.premium_until).to be_within(1.minute).of(1.month.from_now)
    end

    it "idempotente: conferir de novo não cobra nem estende duas vezes" do
      subscription = started
      allow(client).to receive(:preapproval).and_return(preapproval(subscription))
      allow(client).to receive(:authorized_payments_for).and_return([ charge(id: 9001, payment_id: 555, status: "approved", preapproval_id: "pre-gold") ])

      service.sync!(subscription)
      first_until = user.reload.premium_until
      service.sync!(subscription)

      expect(subscription.payments.count).to eq(1)
      expect(user.reload.premium_until).to be_within(1.second).of(first_until)
    end

    it "cobrança do mês seguinte: soma mais 1 mês a partir do vencimento (não perde dias)" do
      subscription = started
      allow(client).to receive(:preapproval).and_return(preapproval(subscription))
      allow(client).to receive(:authorized_payments_for).and_return([ charge(id: 1, payment_id: 501, status: "approved", preapproval_id: "pre-gold") ])
      service.sync!(subscription)
      due = user.reload.premium_until

      allow(client).to receive(:authorized_payments_for).and_return([
        charge(id: 1, payment_id: 501, status: "approved", preapproval_id: "pre-gold"),
        charge(id: 2, payment_id: 502, status: "approved", preapproval_id: "pre-gold", date: 1.minute.from_now)
      ])
      service.sync!(subscription)

      expect(user.reload.premium_until).to be_within(1.minute).of(due + 1.month)
      expect(subscription.payments.approved.count).to eq(2)
    end

    it "cobrança recusada: Payment rejeitado e o plano não muda" do
      subscription = started
      allow(client).to receive(:preapproval).and_return(preapproval(subscription))
      allow(client).to receive(:authorized_payments_for).and_return([ charge(id: 1, payment_id: 777, status: "rejected", preapproval_id: "pre-gold") ])

      service.sync!(subscription)

      expect(subscription.payments.sole.state).to eq("rejected")
      expect(user.reload.plan).to eq(free)
    end

    it "cancelada pelo Mercado Pago (cobranças recusadas): fica cancelada, o plano vale até o fim do período" do
      subscription = started
      user.update!(plan: gold, premium_until: 5.days.from_now)
      allow(client).to receive(:preapproval).and_return(preapproval(subscription, status: "cancelled", next_payment: nil))
      allow(client).to receive(:authorized_payments_for).and_return([])

      service.sync!(subscription)

      expect(subscription.reload).to have_attributes(status: "cancelled", cancelled_by: "mercado_pago")
      expect(user.reload.plan).to eq(gold)
    end

    it "assinou outro plano: quando a nova é autorizada, a antiga para de cobrar" do
      plus_subscription = started(plus)
      plus_subscription.update!(status: "authorized")
      gold_subscription = started(gold)
      allow(client).to receive(:preapproval).and_return(preapproval(gold_subscription))
      allow(client).to receive(:authorized_payments_for).and_return([])
      allow(client).to receive(:update_preapproval)

      service.sync!(gold_subscription)

      expect(client).to have_received(:update_preapproval).with("pre-plus", status: "cancelled")
      expect(plus_subscription.reload).to have_attributes(status: "cancelled", cancelled_by: "replaced")
    end
  end

  describe "#cancel!" do
    it "para as cobranças no Mercado Pago e mantém o plano até o fim do período pago" do
      subscription = started
      subscription.update!(status: "authorized")
      user.update!(plan: gold, premium_until: 20.days.from_now)
      expect(client).to receive(:update_preapproval).with("pre-gold", status: "cancelled").and_return({})

      service.cancel!(subscription, by: "user")

      expect(subscription.reload).to have_attributes(status: "cancelled", cancelled_by: "user")
      expect(user.reload).to have_attributes(plan: gold)
      expect(user.premium_until).to be > 19.days.from_now
    end
  end

  describe "notificações" do
    it "subscription_authorized_payment: acha a assinatura pela cobrança e confere" do
      subscription = started
      allow(client).to receive(:authorized_payment).with("9001").and_return("id" => 9001, "preapproval_id" => "pre-gold")
      allow(client).to receive(:preapproval).and_return(preapproval(subscription))
      allow(client).to receive(:authorized_payments_for).and_return([ charge(id: 9001, payment_id: 555, status: "approved", preapproval_id: "pre-gold") ])

      service.handle_notification("subscription_authorized_payment", "9001")

      expect(user.reload.plan).to eq(gold)
    end

    it "assinatura nossa sem conta (conta apagada): cancela no Mercado Pago" do
      allow(client).to receive(:preapproval).with("orfa").and_return(
        "id" => "orfa", "status" => "authorized", "external_reference" => "geomatch-subscription:#{SecureRandom.uuid}"
      )
      expect(client).to receive(:update_preapproval).with("orfa", status: "cancelled")

      service.handle_notification("subscription_preapproval", "orfa")
    end

    it "assinatura de outra integração na mesma conta: não mexe" do
      allow(client).to receive(:preapproval).with("outra").and_return("id" => "outra", "status" => "authorized", "external_reference" => "loja-x")
      expect(client).not_to receive(:update_preapproval)

      service.handle_notification("subscription_preapproval", "outra")
    end

    it "notificação 'payment' de cobrança de assinatura é tratada (devolve true)" do
      subscription = started
      allow(client).to receive(:preapproval).and_return(preapproval(subscription))
      allow(client).to receive(:authorized_payments_for).and_return([])

      expect(service.handle_payment("id" => 1, "external_reference" => "geomatch-subscription:#{subscription.id}")).to be(true)
      expect(service.handle_payment("id" => 2, "external_reference" => "outra-coisa")).to be(false)
    end
  end
end
