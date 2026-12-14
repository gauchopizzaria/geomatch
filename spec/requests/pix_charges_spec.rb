require "rails_helper"

# Tela "Pagar com Pix" (/pix/:token), webhook do Inter e o depósito pela carteira
# com a cobrança Pix do Inter ligada (PixChargeService).
RSpec.describe "Pix pelo Inter", type: :request do
  let(:user) { create(:user, onboarding_completed: true) }
  let(:copy_paste) { "00020101021226830014br.gov.bcb.pix2561pix.inter.co/qr/v2/cob/abc5204000053039865406050.005802BR6304ABCD" }

  def charge(payment_type: "wallet_deposit", **attrs)
    payment = Payment.create!(user: user, payment_type: payment_type, deposit_amount_cents: 5_000,
                              mercado_pago_checkout_url: "https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=1",
                              **attrs)
    payment.update!(provider: "inter", pix_txid: payment.id.delete("-"), pix_copy_paste: copy_paste,
                    pix_expires_at: 24.hours.from_now)
    payment
  end

  describe "GET /pix/:token" do
    it "mostra o valor, o QR Code, o copia e cola e a opção de cartão — sem login" do
      payment = charge
      allow(PixChargeService).to receive(:sync!).and_return(:waiting)
      token = payment.pix_token

      get pix_charge_path(token)

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".px-amount-value").text).to eq("R$ 50,00")
      expect(page.at_css(".px-qr svg")).to be_present
      expect(page.at_css("#px-code")["value"]).to eq(copy_paste)
      expect(page.at_css(".px-card-link")["href"]).to eq(pix_charge_card_path(token))
      expect(page.at_css("[data-pix-charge-success-url-value]")["data-pix-charge-success-url-value"]).to eq("/carteira?deposito=success")
    end

    it "já pago: mostra 'Pagamento recebido' em vez do QR Code" do
      payment = charge
      allow(PixChargeService).to receive(:sync!).and_return(:paid)

      get pix_charge_path(payment.pix_token)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("[data-pix-charge-target=paid]")["hidden"]).to be_nil
      expect(page.at_css("[data-pix-charge-target=waiting]")["hidden"]).not_to be_nil
      expect(page.at_css(".px-qr svg")).to be_nil
    end

    it "link adulterado ou de outro tipo: 404" do
      get pix_charge_path("nao-existe")
      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("Link de pagamento inválido")

      payment = charge
      get pix_charge_path(payment.signed_id(purpose: :outra_coisa))
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /pix/:token/status" do
    it "devolve o estado e, pago, para onde ir" do
      payment = charge(payment_type: "one_off_message")
      allow(PixChargeService).to receive(:sync!).and_return(:paid)

      get pix_charge_status_path(payment.pix_token)

      expect(response.parsed_body).to eq("state" => "paid", "redirect_url" => "/meu-perfil?payment=success")
      expect(response.headers["Cache-Control"]).to include("no-store")
    end
  end

  describe "GET /pix/:token/cartao" do
    it "leva para o checkout do Mercado Pago do mesmo pagamento" do
      payment = charge

      get pix_charge_card_path(payment.pix_token)

      expect(response).to redirect_to("https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=1")
    end
  end

  describe "POST /webhooks/inter" do
    include ActiveJob::TestHelper

    it "só dispara a consulta das cobranças que existem (aceita a URL com /pix)" do
      payment = charge

      expect {
        post "/webhooks/inter/pix", params: { pix: [ { txid: payment.pix_txid, valor: "50.00" }, { txid: "desconhecido" } ] }, as: :json
      }.to have_enqueued_job(PixChargeSyncJob).with(payment.id).exactly(:once)

      expect(response).to have_http_status(:ok)
    end

    it "payload estranho não quebra (responde 200 para o Inter não reenviar)" do
      post "/webhooks/inter", params: { pix: "lixo" }, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /wallet/deposit com o Inter ligado" do
    it "devolve o link da tela do Pix como checkout_url" do
      sign_in user, scope: :user
      sdk = instance_double(::Mercadopago::SDK)
      preference_api = double("preference")
      allow(::Mercadopago::SDK).to receive(:new).and_return(sdk)
      allow(sdk).to receive(:preference).and_return(preference_api)
      allow(preference_api).to receive(:create)
        .and_return({ "response" => { "id" => "pref-1", "init_point" => "https://mp.example/checkout" } })
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("MERCADO_PAGO_ACCESS_TOKEN").and_return("TEST-token")
      allow(PixChargeService).to receive(:enabled?).and_return(true)
      allow_any_instance_of(PixChargeService).to receive(:create!) do |service, **|
        service.payment.update!(provider: "inter", pix_txid: service.payment.id.delete("-"),
                                pix_copy_paste: copy_paste, pix_expires_at: 24.hours.from_now)
        service.payment
      end

      post "/wallet/deposit", params: { amount_cents: 5_000 }, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["checkout_url"]).to match(%r{/pix/[^/]+\z})
      payment = Payment.find(response.parsed_body["payment_id"])
      expect(payment.mercado_pago_checkout_url).to eq("https://mp.example/checkout") # o cartão continua no MP
    end
  end
end
