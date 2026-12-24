require "rails_helper"

# Termos de Uso (/termos), versão 2.0 — URL informada no Google Play Console (declaração de
# comerciante). Precisa abrir sem login, como página HTML comum, com todo o texto no HTML servido.
RSpec.describe "Termos de Uso (/termos)", type: :request do
  let!(:free_plan) { create(:plan, :free) }

  def page_html
    Nokogiri::HTML(response.body)
  end

  it "abre sem login, como HTML, com o texto completo no HTML servido (sem depender de JavaScript)" do
    get "/termos"

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("text/html")
    expect(response.headers["Content-Disposition"]).to be_nil # não é download

    text = page_html.at_css(".gm-site.lview").text.squish
    expect(text).to include("GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA", "64.653.020/0001-44",
                            "só para maiores de 18 anos", "Versão 2.0 · Vigente a partir de 23 de dezembro de 2026",
                            "suporte@geomatchbr.com", "tolerância zero")
    expect(text).not_to include("GeoMatch Tecnologia LTDA", "GeoMatch LTDA", "GeoMatch Inc.")
  end

  it "metadados: lang pt-BR, título, descrição com a razão social, canonical e Open Graph" do
    get "/termos"
    page = page_html

    expect(page.at_css("html")["lang"]).to eq("pt-BR")
    expect(page.at_css("title").text).to eq("Termos de Uso — GeoMatch")
    description = page.at_css("meta[name=description]")["content"]
    expect(description).to start_with("Termos de Uso do app GeoMatch")
    expect(description).to include("GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA, CNPJ 64.653.020/0001-44")
    expect(page.at_css("link[rel=canonical]")["href"]).to eq("https://geomatchbr.com/termos")
    expect(page.at_css("meta[property='og:title']")["content"]).to eq("Termos de Uso — GeoMatch")
    expect(page.at_css("meta[property='og:url']")["content"]).to eq("https://geomatchbr.com/termos")
    expect(page.at_css("meta[property='og:type']")["content"]).to eq("website")
    expect(page.at_css("meta[property='og:description']")["content"]).to be_present
  end

  it "um h1 só, 18 seções na ordem e um sumário com âncoras que existem" do
    get "/termos"
    page = page_html

    expect(page.css("h1").map { |h| h.text.squish }).to eq([ "Termos de Uso" ])
    titles = page.css("section.lcard[id^='t-'] > h2").map { |h| h.text.squish }
    expect(titles.size).to eq(18)
    expect(titles.first).to eq("1Aceite")
    expect(titles[8]).to eq("9Mimos e carteira")
    expect(titles[15]).to eq("16Comerciante (usuários do EEE e do Reino Unido)")
    expect(titles.last).to eq("18Contato")

    links = page.css(".ltoc a")
    expect(links.size).to eq(18)
    links.each { |a| expect(page.at_css(a["href"])).to be_present }
  end

  it "liga para o suporte por e-mail e o rodapé leva à Política e à exclusão de conta" do
    get "/termos"
    hrefs = page_html.css("a").map { |a| a["href"] }

    expect(hrefs).to include("/politica-de-privacidade", "/exclusao-de-conta", "mailto:suporte@geomatchbr.com")
  end

  it "sem login: cabeçalho do site e um rodapé só (o da página), que leva para /termos" do
    get "/termos"
    page = page_html

    expect(page.at_css(".site-header .brand-name").text).to eq("GeoMatch")
    expect(page.css(".gm-site-footer").size).to eq(1)
    footer_link = page.css(".gm-site-footer a").find { |a| a.text == "Termos de Uso" }
    expect(footer_link["href"]).to eq("/termos")
    expect(page.css(".gm-site-footer a").map(&:text)).to include("Política de Privacidade")
  end

  it "logado (inclusive sem terminar o cadastro): abre sem navegação, e o voltar leva a Meu Perfil" do
    sign_in create(:user, onboarding_completed: false, plan: free_plan), scope: :user
    get "/termos"

    expect(response).to have_http_status(:ok)
    expect(page_html.at_css(".gm-site.lview")).to be_present
    expect(page_html.at_css(".sidebar, .site-header")).to be_nil
    expect(page_html.at_css("a.lback")["href"]).to eq("/meu-perfil")
  end

  it "/termos-de-uso e /terms redirecionam (301) para /termos" do
    get "/termos-de-uso"
    expect(response).to have_http_status(:moved_permanently)
    expect(response.location).to end_with("/termos")

    get "/terms"
    expect(response).to have_http_status(:moved_permanently)
    expect(response.location).to end_with("/termos")
  end

  it "os rodapés da landing e das telas de conta apontam para /termos" do
    get "/"
    expect(page_html.css("a").find { |a| a.text == "Termos de Uso" }["href"]).to eq("/termos")

    get "/users/sign_up"
    expect(page_html.css("a").select { |a| a.text == "Termos de Uso" }.map { |a| a["href"] }.uniq).to eq([ "/termos" ])
  end
end
