require "rails_helper"

# Termos de Uso (/termos) — URL informada no Google Play Console (declaração de comerciante).
# Precisa abrir sem login, como página HTML comum, com todo o texto no HTML servido.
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

    text = page_html.at_css(".lg-terms").text.squish
    expect(text).to include("GeoMatch Tecnologia LTDA", "64.653.020/0001-44", "apenas para maiores de 18 anos")
    expect(page_html.at_css(".lg-updated").text.squish).to eq("Atualizada em 8 de dezembro de 2026")
    expect(text).to include("Vigentes desde 8 de dezembro de 2026", "suporte@geomatchbr.com", "tolerância zero")
    expect(text).not_to include("CONFIRMAR")
  end

  it "metadados: lang pt-BR, título, descrição, canonical e Open Graph" do
    get "/termos"
    page = page_html

    expect(page.at_css("html")["lang"]).to eq("pt-BR")
    expect(page.at_css("title").text).to eq("Termos de Uso — GeoMatch")
    expect(page.at_css("meta[name=description]")["content"]).to start_with("Termos de Uso do app GeoMatch")
    expect(page.at_css("link[rel=canonical]")["href"]).to eq("https://geomatchbr.com/termos")
    expect(page.at_css("meta[property='og:title']")["content"]).to eq("Termos de Uso — GeoMatch")
    expect(page.at_css("meta[property='og:url']")["content"]).to eq("https://geomatchbr.com/termos")
    expect(page.at_css("meta[property='og:type']")["content"]).to eq("website")
    expect(page.at_css("meta[property='og:description']")["content"]).to be_present
  end

  it "um h1 só, 18 seções na ordem pedida e um sumário com âncoras que existem" do
    get "/termos"
    page = page_html

    expect(page.css("h1").map(&:text)).to eq([ "Termos de Uso" ])
    titles = page.css(".lg-card .lg-h").map { |h| h.text.squish }
    expect(titles.size).to eq(18)
    expect(titles.first).to eq("1Identificação e aceite")
    expect(titles[7]).to eq("8GeoMatch Gold: assinatura e pagamentos")
    expect(titles[14]).to eq("15Declaração de comerciante (usuários do EEE e do Reino Unido)")
    expect(titles.last).to eq("18Contato")

    links = page.css(".lg-toc a")
    expect(links.size).to eq(18)
    links.each { |a| expect(page.at_css(a["href"])).to be_present }
  end

  it "liga para a Política de Privacidade, a exclusão de conta e o suporte por e-mail" do
    get "/termos"
    hrefs = page_html.css(".lg-terms a").map { |a| a["href"] }

    expect(hrefs).to include("/politica-de-privacidade", "/exclusao-de-conta", "mailto:suporte@geomatchbr.com")
  end

  it "sem login: com o cabeçalho e o rodapé do site, e o rodapé leva para /termos" do
    get "/termos"
    page = page_html

    expect(page.at_css(".site-header")).to be_present
    footer_link = page.css(".site-footer a").find { |a| a.text == "Termos de Uso" }
    expect(footer_link["href"]).to eq("/termos")
    expect(page.css(".site-footer a").map(&:text)).to include("Política de Privacidade")
  end

  it "logado (inclusive sem terminar o cadastro): abre sem navegação, como a política" do
    sign_in create(:user, onboarding_completed: false, plan: free_plan), scope: :user
    get "/termos"

    expect(response).to have_http_status(:ok)
    expect(page_html.at_css(".lg-terms")).to be_present
    expect(page_html.at_css("a.lg-back")["href"]).to eq("/meu-perfil")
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
