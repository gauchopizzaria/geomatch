require "rails_helper"

# Item 16 do painel do ADM 2: Mimo com foto e voucher de parceiro (nasce desligado).
RSpec.describe "Vouchers de parceiro (ADM 2, item 16)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:luan)  { create(:user, username: "Luan Victor", onboarding_completed: true) }
  let(:clara) { create(:user, username: "Ana Clara", onboarding_completed: true) }
  let!(:owner) { create(:user, admin: true, admin_role: "owner", onboarding_completed: true) }
  let(:headers) { { "Authorization" => "Bearer #{JwtService.encode(sub: owner.id, scope: 'admin', mfa: true)}" } }
  let!(:perfumaria) { Partner.create!(name: "Perfumaria Lis", kind: "perfumaria", city: "Itabuna") }
  let!(:kit) do
    MimoItem.create!(name: "Kit Lis", icon: "🌸", category: "beleza", position: 1, active: true, tiers: [],
                     reward_kind: "voucher", partner: perfumaria, price_cents: 8_990, receiver_value_cents: 7_911,
                     partner_payout_cents: 7_500, voucher_valid_days: 30, redeem_instructions: "Mostre o QR no caixa.",
                     expiry_action: "balance")
  end

  before do
    allow(MatchChannel).to receive(:broadcast_to)
    allow(PushNotificationJob).to receive(:perform_later)
    allow(MpTransferService).to receive(:call)
  end

  def enable! = AppConfig.set("vouchers_enabled", true)

  def give_balance(user, cents)
    (user.wallet || user.create_wallet!).update!(balance_cents: cents)
  end

  def pending_mimo(item = kit)
    MimoTransaction.create!(sender: luan, receiver: clara, mimo_item: item, tier: "voucher", item_label: item.name,
                            price_cents: 8_990, receiver_value_cents: 7_911, mp_fee_cents: 450, platform_fee_cents: 629)
  end

  def store_login(partner = perfumaria)
    code = partner.rotate_access_code!
    post "/loja/entrar", params: { access_code: code }
  end

  it "nasce desligado: o voucher não aparece no catálogo nem pode ser enviado" do
    sign_in luan, scope: :user
    get "/mimos/catalogo", params: { receiver_id: clara.id }
    expect(response.body).not_to include("Kit Lis")
    expect { MimoSelection.from_item(kit) }.to raise_error(MimoSelection::InvalidError)
  end

  describe "ligado" do
    before { enable! }

    it "no catálogo: um preço só, 'retira na loja'" do
      sign_in luan, scope: :user
      get "/mimos/catalogo", params: { receiver_id: clara.id }
      card = Nokogiri::HTML(response.body).css(".ms-card").find { |c| c["data-name"] == "Kit Lis" }
      expect(card.at_css(".ms-card-price").text).to include("R$ 89,90 · retira na loja")
      expect(JSON.parse(card["data-tiers"]).map { |t| t["key"] }).to eq([ "voucher" ])
    end

    it "pago com o saldo: gera o voucher e NÃO credita a carteira de quem recebe" do
      give_balance(luan, 20_000)
      sign_in luan, scope: :user
      post "/mimo/enviar", params: { receiver_id: clara.id, mimo_item_id: kit.id, tier: "voucher" }, as: :json
      expect(response).to have_http_status(:created)

      voucher = Voucher.last
      expect(voucher).to have_attributes(status: "issued", partner_id: perfumaria.id, partner_payout_cents: 7_500, receiver_id: clara.id)
      expect(voucher.code.length).to eq(Voucher::CODE_LENGTH)
      expect(clara.reload.wallet&.balance_cents.to_i).to eq(0)
      expect(luan.wallet.reload.balance_cents).to be < 20_000
    end

    it "pago por Pix/cartão (MimoPaymentService.complete!): voucher, sem crédito e sem mover para o bolsão" do
      mt = pending_mimo
      MimoPaymentService.complete!(mt)
      expect(mt.reload).to be_completed
      expect(Voucher.find_by(mimo_transaction_id: mt.id)).to be_present
      expect(clara.reload.wallet&.balance_cents.to_i).to eq(0)
      expect(MpTransferService).not_to have_received(:call)

      sign_in clara, scope: :user
      get "/mimos/recebido/#{mt.id}"
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".mg-voucher-qr svg")).to be_present
      expect(page.text).to include("Retire na Perfumaria Lis")
      expect(page.text).not_to include("entraram na sua carteira")
    end

    it "lista de códigos da loja: usa um por voucher e, quando acaba, o mimo sai do app" do
      kit.update!(codes_source: "partner_list")
      PartnerCode.create!(partner: perfumaria, mimo_item: kit, code: "LIS-0001")
      expect(kit.voucher_on_sale?).to be(true)

      mt = pending_mimo
      MimoPaymentService.complete!(mt)
      expect(Voucher.find_by(mimo_transaction_id: mt.id).code).to eq("LIS0001")
      expect(kit.reload.voucher_on_sale?).to be(false)
    end

    it "sem estoque na hora do pagamento: vira saldo para quem recebeu (ninguém paga por nada)" do
      kit.update!(max_quantity: 1)
      MimoPaymentService.complete!(pending_mimo)
      MimoPaymentService.complete!(pending_mimo)
      expect(Voucher.count).to eq(1)
      expect(clara.reload.wallet.balance_cents).to eq(7_911)
    end

    describe "página da loja (/loja)" do
      let!(:voucher) { MimoPaymentService.complete!(pending_mimo) && Voucher.last }

      it "entra com o código de acesso, confere e confirma a entrega uma vez só" do
        get "/loja"
        expect(response.body).to include("Código de acesso")

        store_login
        get "/loja/voucher", params: { code: voucher.display_code.downcase }, as: :json
        expect(response.parsed_body).to include("product" => "Kit Lis", "receiver" => "Ana", "can_redeem" => true)

        post "/loja/confirmar", params: { code: voucher.code }, as: :json
        expect(response).to have_http_status(:ok)
        expect(voucher.reload).to be_redeemed

        post "/loja/confirmar", params: { code: voucher.code }, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["error"]).to include("já foi retirado")
      end

      it "outra loja não vê o voucher" do
        other = Partner.create!(name: "Bar do Porto")
        store_login(other)
        get "/loja/voucher", params: { code: voucher.code }, as: :json
        expect(response).to have_http_status(:not_found)
        post "/loja/confirmar", params: { code: voucher.code }, as: :json
        expect(voucher.reload).to be_issued
      end

      it "código de acesso errado não entra" do
        post "/loja/entrar", params: { access_code: "ERRADO123456" }
        get "/loja/voucher", params: { code: voucher.code }, as: :json
        expect(response).to have_http_status(:unauthorized)
      end
    end

    describe "vencimento" do
      it "avisa 7 dias antes e, vencido sem uso, vira saldo para quem recebeu" do
        MimoPaymentService.complete!(pending_mimo)
        voucher = Voucher.last

        travel_to(voucher.expires_at - 6.days) { expect(VoucherRules.warn_expiring!).to eq(1) }
        travel_to(voucher.expires_at + 1.minute) do
          expect(VoucherRules.expire_due!).to eq(1)
          expect(voucher.reload.status).to eq("converted")
          expect(clara.reload.wallet.balance_cents).to eq(7_911)
          expect(VoucherRules.expire_due!).to eq(0) # não credita duas vezes
        end
      end

      it "se o dono escolheu, volta para quem enviou (sem a taxa do cartão/Pix)" do
        kit.update!(expiry_action: "refund")
        MimoPaymentService.complete!(pending_mimo)
        voucher = Voucher.last
        travel_to(voucher.expires_at + 1.minute) { VoucherRules.expire_due! }
        expect(voucher.reload.status).to eq("returned")
        expect(luan.reload.wallet.balance_cents).to eq(8_990 - 450)
        expect(clara.reload.wallet&.balance_cents.to_i).to eq(0)
      end
    end

    describe "estorno" do
      it "cancela o voucher a retirar; já retirado não estorna sozinho" do
        mt = pending_mimo
        MimoPaymentService.complete!(mt)
        MimoRefundService.call(mimo_transaction: mt.reload, reason: "teste")
        expect(Voucher.last.status).to eq("canceled")
        expect(clara.reload.wallet&.balance_cents.to_i).to eq(0) # nada para reverter

        mt2 = pending_mimo
        MimoPaymentService.complete!(mt2)
        Voucher.find_by(mimo_transaction_id: mt2.id).update!(status: "redeemed", redeemed_at: Time.current)
        expect { MimoRefundService.call(mimo_transaction: mt2.reload) }.to raise_error(MimoRefundService::InvalidStateError, /retirado/)
        expect(mt2.reload).to be_completed
      end
    end
  end

  describe "Central → Parceiros e vouchers" do
    before do
      enable!
      MimoPaymentService.complete!(pending_mimo)
      Voucher.last.update!(status: "redeemed", redeemed_at: Time.current)
    end

    it "mostra o que falta pagar e só dono/financeiro marcam como pago" do
      get "/api/v1/admin/vouchers", headers: headers
      body = response.parsed_body
      expect(body["totals"]["owed_cents"]).to eq(7_500)
      expect(body["partners"].first["owed_cents"]).to eq(7_500)

      support = create(:user, admin: true, admin_role: "support", onboarding_completed: true)
      get "/api/v1/admin/vouchers", headers: { "Authorization" => "Bearer #{JwtService.encode(sub: support.id, scope: 'admin', mfa: true)}" }
      expect(response).to have_http_status(:forbidden)

      post "/api/v1/admin/vouchers/partners/#{perfumaria.id}/pay", params: { reference: "Pix 123" }, headers: headers, as: :json
      expect(response.parsed_body).to include("count" => 1, "cents" => 7_500)
      expect(Voucher.last.partner_paid_at).to be_present
      expect(AdminLog.where(action: "partner_paid").count).to eq(1)

      get "/api/v1/admin/wallet/summary", headers: headers
      expect(response.parsed_body.dig("reconciliation", "vouchers", "owed_cents")).to eq(0)
    end

    it "ligar exige o dono e a confirmação dos Termos" do
      patch "/api/v1/admin/vouchers/settings", params: { enabled: true }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      patch "/api/v1/admin/vouchers/settings", params: { enabled: false }, headers: headers, as: :json
      expect(response.parsed_body["enabled"]).to be(false)

      finance = create(:user, admin: true, admin_role: "finance", onboarding_completed: true)
      patch "/api/v1/admin/vouchers/settings", params: { enabled: true, terms_updated: true },
                                               headers: { "Authorization" => "Bearer #{JwtService.encode(sub: finance.id, scope: 'admin', mfa: true)}" }, as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it "cadastra parceiro, gera o acesso da loja e importa a lista de códigos" do
      post "/api/v1/admin/vouchers/partners", params: { partner: { name: "Floricultura Sol", kind: "floricultura" } }, headers: headers, as: :json
      expect(response).to have_http_status(:created)
      partner = Partner.find(response.parsed_body.dig("partner", "id"))

      post "/api/v1/admin/vouchers/partners/#{partner.id}/access", headers: headers, as: :json
      code = response.parsed_body["access_code"]
      expect(Partner.authenticate(code)).to eq(partner)

      post "/api/v1/admin/vouchers/partners/#{perfumaria.id}/codes", params: { mimo_item_id: kit.id, codes: "A1\nA2\nA1" }, headers: headers, as: :json
      expect(response.parsed_body).to include("added" => 2)
    end

    it "salva o mimo de voucher com um preço só pelo editor de mimos" do
      beleza = MimoItem.categories(include_inactive: true).find { |c| c[:key] == "beleza" }
      post "/api/v1/admin/mimos/items", params: { item: { name: "Buquê Sol", icon: "💐", category_id: beleza[:id], active: true,
                                                          reward_kind: "voucher", price_cents: 12_000, partner_id: perfumaria.id,
                                                          partner_payout_cents: 10_000, voucher_valid_days: 15,
                                                          redeem_instructions: "Retire no balcão.", expiry_action: "refund" } },
                                        headers: headers, as: :json
      expect(response).to have_http_status(:created)
      expect(response.parsed_body["item"]).to include("reward_kind" => "voucher", "price_cents" => 12_000, "partner_name" => "Perfumaria Lis")
    end
  end
end
