require "rails_helper"

# Página inicial com o oi e as conexões (prévia "GeoMatch: prévia do site novo").
# Depoimentos, título, faixas .hl e o botão da App Store não mudam.
RSpec.describe "Página inicial com oi e conexões", type: :request do
  let(:base) { { "likes_right_unlimited" => true, "see_who_liked_me" => true, "see_who_i_liked" => true } }
  let!(:free) { create(:plan, :free) }
  let!(:plus) { create(:plan, code: "plus", name: "Plus", price_cents: 2290, features: base.merge("unlimited_messages" => true)) }
  let!(:gold) { create(:plan, code: "gold", name: "Gold", price_cents: 5490, features: base.merge("unlimited_messages" => true)) }

  def page = Nokogiri::HTML(response.body)
  def text = page.text.squish

  before { get "/" }

  it "explica o oi de 24 horas no passo a passo e no hero" do
    expect(page.at_css(".hero-support").text).to eq(
      "Conecte-se, converse e marque algo. Quem está mais perto aparece primeiro. Só conexões reais."
    )
    steps = page.css(".step-card h3").map(&:text)
    expect(steps).to include("Abra o mapa", "Dê um oi", "Conecte de verdade")
    expect(text).to include("Gostou de alguém? Dê um oi, que vale por 24 horas.")
    expect(text).to include("Se os dois derem oi, vocês se conectam e a conversa abre.")
  end

  it "tem os blocos Dar um oi e Conexões, com os quatro laços de lugar" do
    tags = page.css(".feature-tag").map(&:text)
    expect(tags).to eq([ "O mapa em tempo real", "Dar um oi", "Conexões", "Chat instantâneo",
                         "Bloqueio e controle", "Explorar cidades · Gold", "Perfil verificado",
                         "Central de Segurança" ])
    expect(page.css(".ties b").map(&:text)).to eq([ "Menos de 300 metros", "Mesmo bairro", "Mesma cidade", "Mesmo estado" ])
    imgs = page.css(".feature-media img").map { |i| i["src"] }
    %w[site-mapa-oi site-inicio-oi site-conexao site-cidades-oi site-perfil-oi].each do |name|
      expect(imgs.any? { |src| src.include?(name) }).to be(true), "faltou #{name}"
    end
  end

  it "não fala mais em match nem em curtida" do
    visible = page.css(".gm-site").text
    expect(visible).not_to match(/\bmatch\b/i)
    expect(visible).not_to match(/curtida/i)
  end

  it "Plus mostra Mensagens ilimitadas só quando o banco libera; Gold com Explorar outras cidades" do
    expect(page.css(".gold-panel.plus li").map(&:text)).to eq(
      [ "Interação no mapa ilimitada", "Ver quem te deu oi", "Ver os ois que você enviou", "Mensagens ilimitadas" ]
    )
    gold_items = page.css(".gold-panel:not(.plus) li").map(&:text)
    expect(gold_items).to include("Ver os ois que você enviou", "Explorar outras cidades")
    expect(gold_items).not_to include("Badge Gold exclusivo no perfil")
  end

  it "perguntas novas sobre o oi, com o limite do Free vindo da configuração" do
    summaries = page.css(".faq summary").map(&:text)
    expect(summaries).to include("Como começo uma conversa?", "O que acontece se o meu oi vencer?",
                                 "A pessoa sabe que eu dei oi?", "Quem aparece primeiro para mim?")
    expect(summaries).not_to include("Preciso dar match para conversar?")
    expect(text).to include("No plano grátis, são 3 mensagens por dia.")
  end

  it "mantém título, botão da App Store e depoimentos" do
    expect(page.at_css(".hero h1").text.squish).to eq("Veja quem está aqui agora.")
    expect(page.at_css(".hero .btn--gold").text.squish).to include("Baixar para iPhone", "App Store")
    expect(text).to include("Camila R., 24 anos")
  end
end
