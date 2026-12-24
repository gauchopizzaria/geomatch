require "rails_helper"

# Passo 11 das correções LGPD: regras dos Mimos e da carteira.
RSpec.describe "Mimos: regras (Passo 11)", type: :request do
  let(:luan)  { create(:user, username: "Luan Victor", onboarding_completed: true) }
  let(:clara) { create(:user, username: "Maria Clara", onboarding_completed: true) }

  let!(:rosa) do
    tiers = MimoItem::TIER_KEYS.zip([ 290, 490, 1_000 ]).map { |key, cents| { "key" => key, "label" => key, "price_cents" => cents } }
    MimoItem.create!(name: "Rosa", icon: "🌹", category: "rapidos", position: 1, active: true,
                     tiers: tiers, price_cents: 290, receiver_value_cents: 0)
  end

  before { sign_in luan, scope: :user }

  describe "11.1 Mimo para celular" do
    it "fica desligado mesmo se a Central ligar (o resgate ainda não existe)" do
      AppConfig.update_mimo_settings!("phone_gift_enabled" => true)

      expect(AppConfig::MIMO_DEFAULTS["phone_gift_enabled"]).to be(false)
      expect(MimoRules.phone_gift_available?).to be(false)

      expect {
        post "/mimo/enviar", params: { mimo_item_id: rosa.id, tier: "simples", phone: "(71) 99999-0000" }, as: :json
      }.not_to change(MimoTransaction, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["error"]).to include("telefone está desligado")
    end

    it "o catálogo sem pessoa explica que só dá para enviar a quem já tem conta" do
      get "/mimos/catalogo"

      expect(response.body).to include("Mimos só vão para quem já tem GeoMatch")
      expect(response.body).not_to include("Ela recebe um SMS")
    end
  end

  describe "11.3 Adicionar saldo" do
    it "mostra o mínimo de saque da configuração" do
      AppConfig.update_mimo_settings!("min_withdrawal_cents" => 15_050)

      get "/mimos/depositar"

      expect(Nokogiri::HTML(response.body).at_css(".wl-note").text.squish)
        .to eq("O saldo fica guardado na sua carteira. Saque via Pix a partir de R$ 150,50.")
    end
  end

  describe "11.4 aviso antes do primeiro envio" do
    it "no catálogo: taxa, quanto a pessoa recebe, sem obrigação e presente simbólico" do
      get "/mimos/catalogo", params: { receiver_id: clara.id }
      page = Nokogiri::HTML(response.body)
      notice = page.at_css(".ms-sheet .ms-first-notice").text.squish

      expect(notice).to include("taxa do serviço é de 12%", "Maria recebe", "(88% do valor)",
                                "nenhuma obrigação de responder", "presente simbólico")
      expect(page.at_css(".ms-first-notice [data-mimo-send-target=receiverValue]")).to be_present
      tiers = JSON.parse(page.at_css(".ms-card")["data-tiers"])
      expect(tiers.map { |t| t["receiver"] }).to eq([ "R$ 2,55", "R$ 4,31", "R$ 8,80" ])
    end

    it "no Mimo do seu jeito também" do
      get "/mimos/do-seu-jeito", params: { receiver_id: clara.id }

      expect(Nokogiri::HTML(response.body).at_css(".ms-first-notice").text.squish)
        .to include("12%", "Maria recebe 88% do valor", "presente simbólico")
    end

    it "some depois do primeiro Mimo pago" do
      MimoTransaction.create!(sender: luan, receiver: clara, item_label: "rosa", tier: "simples",
                              price_cents: 290, receiver_value_cents: 255, status: "completed")

      get "/mimos/catalogo", params: { receiver_id: clara.id }

      expect(response.body).not_to include("ms-first-notice")
    end
  end
end
