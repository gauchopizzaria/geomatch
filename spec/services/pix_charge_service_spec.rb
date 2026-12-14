require "rails_helper"

# Cobrança Pix pelo Banco Inter (API Pix: PUT/GET/PATCH /pix/v2/cob/{txid}) para
# depósito na carteira, Mimo e mensagem avulsa. Cartão segue no Mercado Pago.
RSpec.describe PixChargeService do
  let(:base) { "https://cdpj.partners.bancointer.com.br" }
  let(:key)  { OpenSSL::PKey::RSA.new(2048) }
  let(:cert) do
    c = OpenSSL::X509::Certificate.new
    c.version = 2
    c.serial = 1
    c.subject = c.issuer = OpenSSL::X509::Name.parse("/CN=geomatch-teste")
    c.public_key = key.public_key
    c.not_before = Time.now - 60
    c.not_after = Time.now + 3600
    c.sign(key, OpenSSL::Digest.new("SHA256"))
    c
  end
  let(:env) do
    {
      "PIX_CHARGE_PROVIDER" => "inter",
      "INTER_PIX_KEY" => "12345678000199",
      "INTER_CLIENT_ID" => "client-id",
      "INTER_CLIENT_SECRET" => "client-secret",
      "INTER_CERT_PEM" => cert.to_pem.gsub("\n", "\\n"),
      "INTER_KEY_PEM" => key.to_pem.gsub("\n", "\\n"),
      "INTER_ENV" => nil, "INTER_API_URL" => nil, "INTER_CONTA_CORRENTE" => nil,
      "INTER_CERT_PATH" => nil, "INTER_KEY_PATH" => nil,
      "APP_BASE_URL" => "https://geomatchbr.com.br"
    }
  end
  let(:user) { create(:user) }
  let(:copy_paste) { "00020101021226830014br.gov.bcb.pix2561pix.inter.co/qr/v2/cob/abc5204000053039865406050.005802BR6304ABCD" }

  before do
    allow(ENV).to receive(:[]).and_call_original
    env.each { |name, value| allow(ENV).to receive(:[]).with(name).and_return(value) }
    stub_request(:post, "#{base}/oauth/v2/token")
      .to_return(status: 200, headers: { "Content-Type" => "application/json" },
                 body: { access_token: "tok-pix", expires_in: 3600 }.to_json)
  end

  def json(body, status: 200) = { status: status, headers: { "Content-Type" => "application/json" }, body: body.to_json }

  def deposit(amount_cents: 5_000)
    Payment.create!(user: user, payment_type: "wallet_deposit", deposit_amount_cents: amount_cents,
                    mercado_pago_checkout_url: "https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=1",
                    mercado_pago_preference_id: "pref-1")
  end

  def with_charge(payment, valor: "50.00")
    payment.update!(provider: "inter", pix_txid: described_class.txid_for(payment), pix_copy_paste: copy_paste,
                    pix_expires_at: 24.hours.from_now, provider_payload: { "valor" => { "original" => valor } })
    payment
  end

  def stub_cob(payment, status:, valor: "50.00", pix: [ { "valor" => valor, "endToEndId" => "E123" } ])
    stub_request(:get, "#{base}/pix/v2/cob/#{payment.pix_txid}")
      .to_return(json({ txid: payment.pix_txid, status: status, valor: { original: valor },
                        pix: (status == "CONCLUIDA" ? pix : nil) }.compact))
  end

  describe ".enabled?" do
    it "liga só com PIX_CHARGE_PROVIDER=inter, a chave Pix e as credenciais do Inter" do
      expect(described_class).to be_enabled

      allow(ENV).to receive(:[]).with("INTER_PIX_KEY").and_return(nil)
      expect(described_class).not_to be_enabled

      allow(ENV).to receive(:[]).with("INTER_PIX_KEY").and_return("12345678000199")
      allow(ENV).to receive(:[]).with("PIX_CHARGE_PROVIDER").and_return(nil)
      expect(described_class).not_to be_enabled
    end
  end

  describe ".attach!" do
    it "cria a cobrança no Inter com txid do Payment e troca o checkout_url pela tela do Pix" do
      payment = deposit
      txid = payment.id.delete("-")
      create_cob = stub_request(:put, "#{base}/pix/v2/cob/#{txid}")
        .with(headers: { "Authorization" => "Bearer tok-pix" },
              body: { calendario: { expiracao: 86_400 }, valor: { original: "50.00" }, chave: "12345678000199",
                      solicitacaoPagador: "Depósito na carteira GeoMatch" }.to_json)
        .to_return(json({ txid: txid, status: "ATIVA", pixCopiaECola: copy_paste }, status: 201))

      described_class.attach!(payment, amount_cents: 5_000, description: "Depósito na carteira GeoMatch")

      expect(create_cob).to have_been_requested
      payment.reload
      expect(payment).to have_attributes(provider: "inter", pix_txid: txid, pix_copy_paste: copy_paste)
      expect(payment.pix_expires_at).to be_within(1.minute).of(24.hours.from_now)
      expect(payment.checkout_url).to start_with("https://geomatchbr.com.br/pix/")
      expect(Payment.find_by_pix_token(payment.checkout_url.split("/").last)).to eq(payment)
    end

    it "se o Inter recusar, segue só com o Mercado Pago (a compra não quebra)" do
      payment = deposit
      stub_request(:put, %r{/pix/v2/cob/}).to_return(json({ title: "Chave inválida" }, status: 400))

      expect(described_class.attach!(payment, amount_cents: 5_000, description: "x")).to eq(payment)
      expect(payment.reload.pix_txid).to be_nil
      expect(payment.provider).to eq("mercado_pago")
      expect(payment.checkout_url).to eq("https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=1")
    end

    it "não faz nada com o Inter desligado nem para assinatura/plano" do
      allow(ENV).to receive(:[]).with("PIX_CHARGE_PROVIDER").and_return(nil)
      described_class.attach!(deposit, amount_cents: 5_000, description: "x")

      allow(ENV).to receive(:[]).with("PIX_CHARGE_PROVIDER").and_return("inter")
      plan_payment = create(:payment, user: user)
      described_class.attach!(plan_payment, amount_cents: 2_990, description: "x")

      expect(a_request(:put, %r{/pix/v2/cob/})).not_to have_been_made
    end
  end

  describe ".sync!" do
    it "depósito pago no Pix: aprova, credita a carteira e guarda o comprovante sem mexer nos campos do MP" do
      payment = with_charge(deposit)
      stub_cob(payment, status: "CONCLUIDA")

      expect(described_class.sync!(payment, force: true)).to eq(:paid)

      payment.reload
      expect(payment).to be_approved
      expect(payment.paid_at).to be_present
      expect(payment.provider).to eq("inter")
      expect(payment.provider_payload).to include("provider" => "inter", "status" => "CONCLUIDA")
      expect(payment.mercado_pago_payment_id).to be_nil
      expect(user.reload.wallet.balance_cents).to eq(5_000)
    end

    it "repetir a consulta (tela + webhook + job) não credita duas vezes" do
      payment = with_charge(deposit)
      stub_cob(payment, status: "CONCLUIDA")

      3.times { described_class.sync!(payment.reload, force: true) }

      expect(user.reload.wallet.balance_cents).to eq(5_000)
    end

    it "mensagem avulsa paga: credita UMA mensagem, mesmo consultando de novo" do
      payment = with_charge(Payment.create!(user: user, payment_type: "one_off_message"), valor: "1.99")
      stub_cob(payment, status: "CONCLUIDA", valor: "1.99")

      expect { 2.times { described_class.sync!(payment.reload, force: true) } }
        .to change { user.reload.one_off_message_credits }.by(1)
    end

    it "valor pago menor que o cobrado não conta como pago" do
      payment = with_charge(deposit)
      stub_cob(payment, status: "CONCLUIDA", valor: "50.00", pix: [ { "valor" => "5.00" } ])

      expect(described_class.sync!(payment, force: true)).to eq(:waiting)
      expect(payment.reload).to be_created
      expect(user.reload.wallet).to be_nil
    end

    it "cobrança ainda ativa: segue esperando" do
      payment = with_charge(deposit)
      stub_cob(payment, status: "ATIVA")

      expect(described_class.sync!(payment, force: true)).to eq(:waiting)
      expect(payment.reload).to be_created
    end

    it "cobrança removida (ou vencida) sem pagamento: recusa o Payment" do
      payment = with_charge(deposit)
      stub_cob(payment, status: "REMOVIDA_PELO_PSP")

      expect(described_class.sync!(payment, force: true)).to eq(:expired)
      expect(payment.reload).to be_rejected
    end

    it "cobrança vencida não recusa se a pessoa foi para o cartão (MP já tem um pagamento)" do
      payment = with_charge(deposit)
      payment.update!(pix_expires_at: 1.day.ago, mercado_pago_payment_id: "999", state: "pending")
      stub_cob(payment, status: "ATIVA")

      described_class.sync!(payment, force: true)

      expect(payment.reload).to be_pending
    end

    it "Mimo pago no Pix: entrega ao destinatário e não chama a transferência entre contas do MP" do
      receiver = create(:user)
      payment = Payment.create!(user: user, payment_type: "mimo_purchase")
      mimo = MimoTransaction.create!(sender: user, receiver: receiver, payment: payment, item_label: "Café",
                                     price_cents: 1_000, receiver_value_cents: 800, mp_fee_cents: 100,
                                     platform_fee_cents: 100, status: "pending")
      with_charge(payment, valor: "10.00")
      stub_cob(payment, status: "CONCLUIDA", valor: "10.00")
      expect(MpTransferService).not_to receive(:call)

      expect(described_class.sync!(payment, force: true)).to eq(:paid)

      expect(mimo.reload).to be_completed
      expect(receiver.reload.wallet.balance_cents).to eq(800)
    end

    it "Mimo com cobrança vencida: marca o Mimo como falho" do
      payment = Payment.create!(user: user, payment_type: "mimo_purchase")
      mimo = MimoTransaction.create!(sender: user, receiver: create(:user), payment: payment, item_label: "Café",
                                     price_cents: 1_000, receiver_value_cents: 800, status: "pending")
      with_charge(payment, valor: "10.00")
      stub_cob(payment, status: "REMOVIDA_PELO_USUARIO_RECEBEDOR", valor: "10.00")

      described_class.sync!(payment, force: true)

      expect(mimo.reload).to be_failed
    end

    it "sem resposta do Inter: não muda nada" do
      payment = with_charge(deposit)
      stub_request(:get, %r{/pix/v2/cob/}).to_timeout

      expect(described_class.sync!(payment, force: true)).to eq(:waiting)
      expect(payment.reload).to be_created
    end
  end

  describe ".cancel!" do
    it "encerra o QR Code no Inter" do
      payment = with_charge(deposit)
      cancel = stub_request(:patch, "#{base}/pix/v2/cob/#{payment.pix_txid}")
               .with(body: { status: "REMOVIDA_PELO_USUARIO_RECEBEDOR" }.to_json)
               .to_return(json({ status: "REMOVIDA_PELO_USUARIO_RECEBEDOR" }))

      described_class.cancel!(payment)

      expect(cancel).to have_been_requested
    end
  end

  describe "WalletDepositService.sync! com QR Code do Inter" do
    it "confere primeiro no Inter e credita sem consultar o Mercado Pago" do
      payment = with_charge(deposit)
      stub_cob(payment, status: "CONCLUIDA")
      expect(::Mercadopago::SDK).not_to receive(:new)

      WalletDepositService.sync!(payment)

      expect(user.reload.wallet.balance_cents).to eq(5_000)
    end
  end
end
