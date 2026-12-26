require "rails_helper"

# "GeoMatch - Ajustes do site.md", parte A: itens 1, 2, 3, 7, 11 e 13 — já no visual do
# "Pacote do site novo" (site_novo.css, rodapé shared/_site_footer).
RSpec.describe "Ajustes do site — parte A", type: :request do
  let(:base) { { "likes_right_unlimited" => true, "see_who_liked_me" => true, "see_who_i_liked" => true } }
  let!(:free) { create(:plan, :free) }
  let!(:plus) { create(:plan, code: "plus", name: "Plus", price_cents: 1999, features: base.merge("unlimited_messages" => false)) }
  let!(:gold) do
    create(:plan, code: "gold", name: "Gold", price_cents: 4799,
                  features: base.merge("unlimited_messages" => true, "rewind_profile" => true))
  end

  def page = Nokogiri::HTML(response.body)

  describe "página inicial" do
    before { get "/" }

    it "mostra Plus e Gold com preço do banco, sem 'A partir de' (itens 1 e 3)" do
      plus_card = page.at_css(".gold-panel.plus")
      expect(plus_card.at_css(".pn").text.squish).to eq("Plus")
      expect(plus_card.at_css(".price-value").text.squish).to eq("R$ 19,99/mês")
      expect(plus_card.at_css(".pt").text).to eq("Descubra quem te deu oi e aproveite o mapa sem limites.")
      # Sem unlimited_messages no banco, o Plus não promete mensagens ilimitadas
      expect(plus_card.css("li").map(&:text)).to eq([ "Interação no mapa ilimitada", "Ver quem te deu oi", "Ver os ois que você enviou" ])
      expect(plus_card.at_css("a.btn").text).to eq("Assinar Plus")
      expect(plus_card.at_css("a.btn")["href"]).to eq("/plans#plano-plus")

      gold_card = page.at_css(".gold-panel:not(.plus)")
      expect(gold_card.at_css(".pn").text).to eq("Gold")
      expect(gold_card.at_css(".price-value").text.squish).to eq("R$ 47,99/mês")
      expect(gold_card.at_css("a.btn")["href"]).to eq("/plans#plano-gold")
      expect(response.body).not_to include("A partir de", "R$ 47,90")
    end

    it "sem plano no banco não inventa preço: o Plus some e o Gold fica sem valor" do
      plus.update!(active: false)
      gold.update!(active: false)
      get "/"
      expect(page.at_css(".gold-panel.plus")).to be_nil
      expect(page.at_css(".two.two--single")).to be_present
      expect(page.css(".gold-panel .price-value")).to be_empty
      expect(response.body).not_to include("R$ 19,99", "R$ 47,99")
    end

    it "dados estruturados (JSON-LD) com os preços do banco e sem 'GeoMatch Inc.'" do
      app = page.css("script[type='application/ld+json']").map { |s| JSON.parse(s.text) }
               .flatten.find { |j| j["@type"] == "SoftwareApplication" }
      expect(app["offers"].map { |o| [ o["name"], o["price"] ] })
        .to eq([ [ "GeoMatch Free", "0.00" ], [ "GeoMatch Plus", "19.99" ], [ "GeoMatch Gold", "47.99" ] ])
      expect(app.dig("author", "name")).to eq("GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA")
      expect(response.body).not_to include("GeoMatch Inc")
    end

    it "preço muda junto com o banco" do
      gold.update!(price_cents: 5290)
      get "/"
      expect(page.css(".gold-panel:not(.plus) .price-value").text.squish).to eq("R$ 52,90/mês")
    end

    it "texto final diz 18+ e não 'de qualquer idade' (item 1)" do
      expect(page.at_css(".final-incl").text).to include("para maiores de 18 anos (18+)")
      expect(response.body).not_to include("de qualquer idade")
    end

    it "não mexe no título, nas faixas e no botão da App Store" do
      expect(page.at_css("h1.display").inner_html.squish).to eq('Veja quem está <span class="hl">aqui agora.</span>')
      expect(response.body).to include("Baixar para iPhone", "App Store")
    end

    it "não carrega Mapbox nem Turf (item 13)" do
      expect(response.body).not_to include("mapbox-gl.js", "turf.min.js", "leaflet.css")
    end

    it "usa o rodapé único, sem a barra própria antiga (o cabeçalho é o do layout, com o nome)" do
      expect(page.css(".gm-site-footer").size).to eq(1)
      expect(page.css("footer.footer").size).to eq(1)
      expect(page.at_css("header.topbar")).to be_nil
      expect(page.at_css(".site-header .brand-name").text).to eq("GeoMatch")
    end

    it "breadcrumb JSON-LD legível, sem a Central de Segurança (que pede login)" do
      crumbs = page.css("script[type='application/ld+json']").map { |s| JSON.parse(s.text) }
                   .find { |j| j["@type"] == "BreadcrumbList" }
      expect(crumbs["itemListElement"].map { |i| i["name"] }).to eq([ "Home", "Planos" ])
    end

    it "seções novas do site: Mimos com as regras da configuração, perguntas e empresas" do
      mimos = page.at_css("#mimos").text.squish
      expect(mimos).to include("88% ficam com ela e 12% com o GeoMatch", "a partir de R$ 300, 2 dias após o recebimento")
      expect(page.css("#perguntas details").size).to eq(13) # + 4 sobre o oi, - "Preciso dar match"
      expect(page.at_css("#empresas a.btn")["href"]).to start_with("mailto:suporte@geomatchbr.com?subject=Parceria")
      %w[site-hero-mapa site-mapa-oi site-inicio-oi site-conexao site-chat site-bloqueio site-cidades-oi site-perfil-oi site-seguranca site-mimos].each do |img|
        expect(response.body).to match(%r{/assets/geomatch/#{img}(-[0-9a-f]+)?\.jpg})
      end
    end

    it "depoimentos intactos" do
      expect(page.css(".testi-card").size).to eq(8)
      expect(page.css(".testi-who strong").map(&:text)).to include("Camila R., 24 anos", "Marcelo V., 38 anos")
    end
  end

  describe "rodapé único (itens 2 e 7)" do
    %w[/ /plans /suporte /termos /politica-de-privacidade /exclusao-de-conta /users/sign_up /instalar].each do |path|
      it "#{path}: 18+, links certos, nenhum '#' e sem 'GeoMatch Inc.'" do
        get path
        expect(response).to have_http_status(:ok), "#{path} respondeu #{response.status}"
        expect(page.css(".gm-site-footer").size).to eq(1)
        footer = page.at_css(".gm-site-footer")

        expect(footer.at_css(".adult").text.squish).to eq("18+ Proibido para menores de 18 anos")
        links = footer.css("a").to_h { |a| [ a.text.squish, a["href"] ] }
        expect(links).to include(
          "Termos de Uso" => "/termos", "Política de Privacidade" => "/politica-de-privacidade",
          "Ajuda" => "/suporte", "Exclusão de conta" => "/exclusao-de-conta",
          "suporte@geomatchbr.com" => "mailto:suporte@geomatchbr.com",
          "@geomatchbr" => "https://www.instagram.com/geomatchbr/"
        )
        expect(links["Empresas e imprensa"]).to eq("/#empresas")
        expect(footer.at_css(".footer-fine").text)
          .to include("GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA · CNPJ 64.653.020/0001-44", "© #{Time.current.year} GeoMatch")

        expect(page.css("a[href='#']")).to be_empty
        expect(response.body).not_to include("GeoMatch Inc", "GeoMatch Tecnologia LTDA", "Vagas", "Política de Cookies")
      end
    end
  end

  describe "página de Planos (item 2)" do
    it "Gold mostra o modo oculto liberado quando o banco tem allow_invisible" do
      gold.update!(features: gold.features.merge("allow_invisible" => true))
      get "/plans"
      perk = page.css("#plano-gold .pl-perks li").find { |li| li.text.squish == "Modo oculto" }
      expect(perk["class"]).to eq("is-yes")
    end

    it "a migration liga allow_invisible e has_incognito só no Gold" do
      gold.update!(features: gold.features.except("allow_invisible"), has_incognito: false)
      require Rails.root.join("db/migrate/20261224120000_enable_invisible_mode_on_gold_plan")
      ActiveRecord::Migration.suppress_messages { EnableInvisibleModeOnGoldPlan.new.migrate(:up) }

      expect(gold.reload.features["allow_invisible"]).to be(true)
      expect(gold.has_incognito).to be(true)
      expect(plus.reload.features).not_to have_key("allow_invisible")

      user = create(:user, plan: gold)
      expect(user.can_use_invisible_mode?).to be(true)
    end

    it "não anuncia mensagens ilimitadas no Plus" do
      get "/plans"
      expect(page.css("#plano-plus .pl-perks li").map { |li| li.text.squish }).not_to include("Mensagens ilimitadas")
      expect(page.css("#plano-gold .pl-perks li").map { |li| li.text.squish }).to include("Mensagens ilimitadas")
    end
  end

  describe "/suporte (item 1)" do
    it "explica a renovação no cartão e o Pix/débito de 1 mês" do
      get "/suporte"
      answer = page.css(".faq details").find { |d| d.text.include?("Como cancelar minha assinatura?") }
      text = answer.text.squish
      expect(text).to include("No cartão, a assinatura renova todo mês até você cancelar em Meu Perfil › Cancelar assinatura.",
                              "No Pix ou débito, você paga só 1 mês e o plano não renova.")
      expect(answer.at_css("a")["href"]).to eq("mailto:suporte@geomatchbr.com")
      expect(response.body).not_to include("não renovam sozinhos")
    end
  end

  describe "blog (item 11)" do
    it "redireciona /blog e tudo abaixo para a página inicial com 302" do
      [ "/blog", "/blog/categoria/dicas", "/blog/um-post", "/blog/um/post/fundo" ].each do |path|
        get path
        expect(response).to have_http_status(:found), path
        expect(response).to redirect_to("/")
      end
    end
  end

  describe "mapa do site e robots (itens 11 e 13)" do
    it "lista só páginas públicas" do
      get "/sitemap.xml"
      locs = Nokogiri::XML(response.body).remove_namespaces!.xpath("//loc").map(&:text)
      expect(locs).to include("https://geomatchbr.com/", "https://geomatchbr.com/plans", "https://geomatchbr.com/suporte")
      expect(locs.join).not_to include("safety_center", "discover_3d", "blog")
    end

    it "robots.txt não libera páginas com login" do
      robots = File.read(Rails.root.join("public/robots.txt"))
      expect(robots).not_to include("/safety_center", "/discover_3d", "/public/sitemap.xml")
    end
  end

  describe "títulos e descrições próprios (item 13)" do
    {
      "/plans" => "Planos do GeoMatch",
      "/suporte" => "Ajuda e suporte",
      "/users/sign_up" => "Criar conta no GeoMatch",
      "/users/sign_in" => "Entrar no GeoMatch",
      "/politica-de-privacidade" => "Política de Privacidade"
    }.each do |path, title|
      it path do
        get path
        expect(page.at_css("title").text).to start_with(title)
        description = page.at_css("meta[name=description]")["content"]
        expect(description).to be_present
        expect(description).not_to start_with("Veja quem está a até 300 metros de você em tempo real. Chat")
      end
    end
  end

  describe "páginas de erro (item 13)" do
    %w[400 404 422 500 406-unsupported-browser].each do |name|
      it "#{name}.html em português com botão para o início" do
        html = Nokogiri::HTML(File.read(Rails.root.join("public/#{name}.html")))
        expect(html.at_css("html")["lang"]).to eq("pt-BR")
        expect(html.at_css("a.home").text).to eq("Voltar ao início")
        expect(html.at_css("a.home")["href"]).to eq("/")
        expect(html.text).not_to match(/doesn't exist|went wrong|not supported|was rejected/i)
      end
    end
  end
end
