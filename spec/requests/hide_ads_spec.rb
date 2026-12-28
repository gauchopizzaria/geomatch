require "rails_helper"

# "Não ver anúncios" do cartão "Seu plano" em Meu Perfil: ligado de início no Gold,
# travado (GOLD + cadeado) no Plus e no grátis, com o modal "Navegue sem anúncios".
RSpec.describe "Não ver anúncios (Meu Perfil)", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let!(:plus) do
    create(:plan, code: "plus", name: "Plus", price_cents: 2290,
                  features: { "see_who_liked_me" => true, "unlimited_messages" => true })
  end
  let!(:gold) do
    create(:plan, code: "gold", name: "Gold", price_cents: 5490,
                  features: { "see_who_liked_me" => true, "unlimited_messages" => true,
                              "allow_invisible" => true, "rewind_profile" => true })
  end

  def me_profile(user)
    sign_in user, scope: :user
    get "/meu-perfil"
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body)
  end

  def ads_row(page)
    page.at_css(".me-toggle-row[data-privacy-toggle-key-value='hide_ads']")
  end

  describe "Gold" do
    let(:user) { create(:user, onboarding_completed: true, plan: gold, premium_until: 1.month.from_now) }

    it "já vem ligado, com NOVO, os avisos de ligar/desligar e as vantagens do Gold" do
      page = me_profile(user)
      row = ads_row(page)

      expect(row.at_css(".me-toggle-text strong").children.first.text).to eq("Não ver anúncios")
      expect(row.at_css(".me-new-tag").text).to eq("Novo")
      expect(row.at_css(".me-toggle-text span").text).to eq("Navegue pelo app sem anúncios")
      expect(row["class"]).not_to include("is-locked")
      expect(row["data-privacy-toggle-checked-value"]).to eq("true")
      expect(row["data-privacy-toggle-url-value"]).to eq("/privacidade/anuncios")
      expect(row.at_css(".me-switch-lock")).to be_nil

      on = row.at_css("template[data-privacy-toggle-target='onToast']").inner_html
      off = row.at_css("template[data-privacy-toggle-target='offToast']").inner_html
      expect(Nokogiri::HTML(on).at_css(".tt-title").text).to eq("Anúncios ocultos")
      expect(Nokogiri::HTML(on).at_css(".tt-text").text).to eq("Você vai navegar pelo app sem anúncios.")
      expect(Nokogiri::HTML(off).at_css(".tt-title").text).to eq("Anúncios visíveis de novo")
      expect(Nokogiri::HTML(off).at_css(".tt-text").text).to eq("Você pode ocultar quando quiser aqui no seu plano.")
      expect(Nokogiri::HTML(on).at_css(".tt-plan-pill").text).to eq("Gold")

      expect(page.css(".me-plan-perks li").map { |li| li.text.squish })
        .to eq([ "Modo oculto", "Esconder idade", "Sem anúncios", "Voltar ao perfil anterior" ])
      expect(page.at_css(".me-plan-upgrade")).to be_nil
      expect(page.css(".me-gold-tag")).to be_empty
      expect(page.at_css("meta[name='hide-ads']")["content"]).to eq("true")
    end

    it "desliga e liga de novo pelo POST /privacidade/anuncios" do
      sign_in user, scope: :user

      post "/privacidade/anuncios", headers: { "Accept" => "application/json" }
      expect(response.parsed_body).to eq("hide_ads" => false)
      expect(user.reload.ads_hidden?).to be(false)

      get "/meu-perfil"
      page = Nokogiri::HTML(response.body)
      expect(ads_row(page)["data-privacy-toggle-checked-value"]).to eq("false")
      expect(page.at_css("meta[name='hide-ads']")["content"]).to eq("false")

      post "/privacidade/anuncios", headers: { "Accept" => "application/json" }
      expect(response.parsed_body).to eq("hide_ads" => true)
      expect(user.reload.ads_hidden?).to be(true)
    end

    it "se o Gold acabar, os anúncios voltam (mesmo com o interruptor ligado)" do
      user.update_columns(hide_ads: true, plan_id: free_plan.id)
      expect(user.reload.ads_hidden?).to be(false)
    end
  end

  shared_examples "travado no Gold" do |perks|
    it "os três interruptores ficam travados (GOLD + cadeado) e aparece o upgrade" do
      page = me_profile(user)

      rows = page.css(".me-plan-toggles .me-toggle-row")
      expect(rows.size).to eq(3)
      rows.each do |row|
        expect(row["class"]).to include("is-locked")
        expect(row.at_css(".me-gold-tag").text).to eq("Gold")
        expect(row.at_css(".me-switch .me-switch-lock")).to be_present
      end
      expect(ads_row(page)["data-privacy-toggle-upgrade-value"]).to eq("ads")
      expect(ads_row(page)["data-privacy-toggle-checked-value"]).to eq("false")
      expect(ads_row(page).at_css("template")).to be_nil
      expect(page.at_css(".me-new-tag")).to be_nil

      expect(page.css(".me-plan-perks li").map { |li| li.text.squish }).to eq(perks)
      upgrade = page.at_css("a.me-plan-upgrade")
      expect(upgrade.text.squish).to eq("Fazer upgrade para o Gold")
      expect(upgrade["href"]).to eq("/plans#plano-gold")
      expect(page.at_css("meta[name='hide-ads']")["content"]).to eq("false")
    end

    it "o POST responde 403 pedindo o Gold" do
      sign_in user, scope: :user
      post "/privacidade/anuncios", headers: { "Accept" => "application/json" }

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to include("upgrade_required" => true, "plan" => "Gold")
      expect(user.reload[:hide_ads]).to be_nil
    end
  end

  describe "Plus" do
    let(:user) { create(:user, onboarding_completed: true, plan: plus, premium_until: 1.month.from_now) }

    include_examples "travado no Gold", [ "Mensagens ilimitadas", "Veja quem te deu um oi" ]
  end

  describe "Free" do
    let(:user) { create(:user, onboarding_completed: true, plan: free_plan) }

    before do
      allow(AppConfig).to receive(:app).and_call_original
      allow(AppConfig).to receive(:app).with(:free_messages_per_day).and_return(3)
    end

    include_examples "travado no Gold", [ "3 mensagens por dia", "Mapa ao vivo" ]
  end

  it "modal do Gold para anúncios (/plans/modal?type=ads)" do
    sign_in create(:user, onboarding_completed: true, plan: free_plan), scope: :user
    get "/plans/modal", params: { type: "ads" }
    page = Nokogiri::HTML(response.body)

    expect(page.at_css(".um-title").text.squish).to eq("Navegue sem anúncios com o Gold")
    expect(page.at_css(".um-text").text.squish).to eq(
      "Ocultar os anúncios é uma função do plano Gold. Faça o upgrade e use o app sem interrupções."
    )
    expect(page.css(".um-perks li").map { |li| li.text.squish })
      .to eq([ "Não ver anúncios", "Modo oculto no mapa", "Esconder minha idade", "Voltar ao perfil anterior" ])
    expect(page.at_css(".um-cta").text.squish).to eq("Fazer upgrade para o Gold")
    expect(page.at_css(".um-price").text.squish).to eq("R$ 54,90/mês · cancele quando quiser")
    expect(page.at_css(".um-later").text.squish).to eq("Agora não")
  end

  it "sem a coluna hide_ads no banco: o Gold continua sem anúncios e a troca responde 503" do
    user = create(:user, onboarding_completed: true, plan: gold)
    allow(User).to receive(:ads_hiding?).and_return(false)
    allow_any_instance_of(User).to receive(:has_attribute?).and_call_original
    allow_any_instance_of(User).to receive(:has_attribute?).with(:hide_ads).and_return(false)

    expect(user.ads_hidden?).to be(true)
    sign_in user, scope: :user
    post "/privacidade/anuncios", headers: { "Accept" => "application/json" }
    expect(response).to have_http_status(:service_unavailable)
  end
end
