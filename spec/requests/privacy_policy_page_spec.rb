require "rails_helper"

# Política de privacidade (/politica-de-privacidade), versão 2.0 — a única: /privacy redireciona
# para cá. Aberta por "Ler a política completa" (Privacidade e localização), pela Criar conta e pelo rodapé.
RSpec.describe "Política de privacidade", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan) }

  def page_html
    Nokogiri::HTML(response.body)
  end

  it "a tela Privacidade e localização leva até ela" do
    sign_in user, scope: :user
    get "/privacidade"

    expect(page_html.at_css("a.prv-full-policy")["href"]).to eq("/politica-de-privacidade")
  end

  it "conta que o site conta as visitas, sem cookies, sem guardar o IP e sem passar a ninguém" do
    get "/politica-de-privacidade"
    item = page_html.css("#p-3 li").find { |li| li.text.start_with?("Visitas ao site") }.text.squish

    expect(item).to include("de onde as pessoas vêm", "tipo de aparelho", "cidade aproximada", "o que foi tocado")
    expect(item).to include("não usa cookies", "não guarda o endereço IP", "não são passados a ninguém")
  end

  it "logado: sem navegação, 16 seções com sumário, razão social, e o voltar leva a Privacidade e localização" do
    sign_in user, scope: :user
    get "/politica-de-privacidade"
    page = page_html

    expect(page.css("h1").map { |h| h.text.squish }).to eq([ "Política de Privacidade" ])
    expect(page.at_css(".ltop p").text).to eq("Versão 2.0 · Vigente a partir de 23 de dezembro de 2026") # data fixa
    expect(page.at_css("a.lback")["href"]).to eq("/privacidade")
    expect(page.at_css(".sidebar")).to be_nil

    sections = page.css("section.lcard[id^='p-'] > h2").map { |h| h.text.squish }
    expect(sections.size).to eq(16)
    expect(sections.first).to eq("1Quem cuida dos seus dados")
    expect(sections.last).to eq("16Contato")
    expect(page.css(".ltoc a").size).to eq(16)
    page.css(".ltoc a").each { |a| expect(page.at_css(a["href"])).to be_present } # âncoras existem

    text = page.at_css(".gm-site.lview").text.squish
    expect(text).to include("GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA", "CNPJ 64.653.020/0001-44", "ViaCEP")
    expect(text).not_to include("GeoMatch LTDA", "geomatch.com.br")
    expect(page.css("a[href^='mailto:']").map { |a| a["href"] }.uniq).to eq([ "mailto:suporte@geomatchbr.com" ])
  end

  it "sem conta: cabeçalho do site, voltar para o início e um rodapé só" do
    get "/politica-de-privacidade"
    page = page_html

    expect(response).to have_http_status(:ok)
    expect(page.at_css("a.lback")["href"]).to eq("/")
    expect(page.at_css(".site-header")).to be_present
    expect(page.css(".gm-site-footer").size).to eq(1)
  end

  it "/privacy redireciona (301) para a Política única" do
    get "/privacy"

    expect(response).to have_http_status(:moved_permanently)
    expect(response.location).to end_with("/politica-de-privacidade")
  end
end
