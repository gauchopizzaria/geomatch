require "rails_helper"

# Visitas do site (etapa 4 do documento "GeoMatch painel do ADM 2"): Ahoy sem cookies,
# sem IP guardado, sem robôs/monitores/equipe, desligado até o dono ligar.
RSpec.describe "Visitas do site", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  IPHONE_UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1".freeze
  BROWSER = { "User-Agent" => IPHONE_UA }.freeze

  let!(:free_plan) { create(:plan, :free) }
  let!(:owner) { create(:user, admin: true, admin_role: "owner", plan: free_plan, onboarding_completed: true) }

  def admin_headers(user = owner)
    { "Authorization" => "Bearer #{JwtService.encode({ sub: user.id, scope: "admin", mfa: true })}", "Accept" => "application/json" }
  end

  def turn_on!
    AppConfig.set("visits_enabled", true)
  end

  before { allow(SiteVisits::Geo).to receive(:lookup).and_return({}) }

  describe "contagem" do
    it "nasce desligada: abrir o site não conta nada" do
      get "/", headers: BROWSER
      expect(response).to have_http_status(:ok)
      expect(Ahoy::Visit.count).to eq(0)
      expect(Ahoy::Event.count).to eq(0)
    end

    it "ligada, conta a visita e a página, com a origem, sem cookie de rastreio e sem guardar o IP" do
      turn_on!
      get "/?utm_source=instagram&utm_medium=bio", headers: BROWSER

      visit = Ahoy::Visit.sole
      expect(visit).to have_attributes(source: "instagram", os: "iOS", utm_source: "instagram")
      expect(Ahoy::Visit.column_names).not_to include("ip", "user_agent")
      expect(Ahoy::Event.sole).to have_attributes(name: "$view", visit_id: visit.id)
      expect(Ahoy::Event.sole.properties).to eq("page" => "/")
      expect(response.cookies.keys.grep(/ahoy/)).to be_empty
      expect(response.body).to include('data-controller="site-stats"')
    end

    it "a segunda página do mesmo aparelho entra na mesma visita" do
      turn_on!
      get "/", headers: BROWSER
      get "/instalar", headers: BROWSER
      expect(Ahoy::Visit.count).to eq(1)
      expect(Ahoy::Event.where(name: "$view").pluck(Arel.sql("properties->>'page'"))).to contain_exactly("/", "/instalar")
    end

    it "classifica a origem pelo site de onde veio" do
      turn_on!
      get "/", headers: BROWSER.merge("Referer" => "https://www.google.com/")
      expect(Ahoy::Visit.last.source).to eq("google")

      travel 1.hour do
        get "/", headers: BROWSER.merge("Referer" => "https://l.instagram.com/?u=x")
        expect(Ahoy::Visit.order(:id).last.source).to eq("instagram")
      end
      travel 2.hours do
        get "/?gclid=abc", headers: BROWSER
        expect(Ahoy::Visit.order(:id).last.source).to eq("ad")
      end
      travel 3.hours do
        get "/", headers: BROWSER
        expect(Ahoy::Visit.order(:id).last.source).to eq("direct")
      end
    end

    it "grava a cidade aproximada da base local, quando existe" do
      turn_on!
      allow(SiteVisits::Geo).to receive(:lookup).and_return(city: "Salvador", region: "BA", country: "BR")
      get "/", headers: BROWSER
      expect(Ahoy::Visit.sole).to have_attributes(city: "Salvador", region: "BA", country: "BR")
    end

    it "não conta robôs, o vigia de queda, a equipe nem quem já está na conta" do
      turn_on!
      get "/", headers: { "User-Agent" => "Googlebot/2.1 (+http://www.google.com/bot.html)" }
      get "/", headers: { "User-Agent" => "Mozilla/5.0+(compatible; UptimeRobot/2.0; http://www.uptimerobot.com/)" }
      get "/up", headers: BROWSER
      get "/", headers: BROWSER.merge("Cookie" => "gm_staff=1")
      expect(Ahoy::Visit.count).to eq(0)

      sign_in create(:user, plan: free_plan, onboarding_completed: true)
      get "/termos", headers: BROWSER
      expect(Ahoy::Visit.count).to eq(0)
    end

    it "quem é da equipe ganha a marca no aparelho e deixa de ser contado depois de sair" do
      turn_on!
      sign_in owner
      get "/carteira", headers: BROWSER
      expect(response.cookies["gm_staff"]).to eq("1")
    end

    it "um erro na contagem não impede o site de abrir" do
      turn_on!
      allow_any_instance_of(Ahoy::Tracker).to receive(:track).and_raise(ActiveRecord::StatementInvalid, "boom")
      get "/", headers: BROWSER
      expect(response).to have_http_status(:ok)
    end
  end

  describe "eventos do navegador (POST /site/evento)" do
    before { turn_on! }

    it "grava cliques, seções, rolagem, tempo, vídeo e compartilhamento na mesma visita" do
      get "/", headers: BROWSER
      visit = Ahoy::Visit.sole
      [
        { name: "click", page: "/", target: "ios" },
        { name: "section", page: "/", section: "Segurança" },
        { name: "scroll", page: "/", depth: "50" },
        { name: "time", page: "/", seconds: "42" },
        { name: "video", page: "/", act: "play", video: "festa.mp4" },
        { name: "share", page: "/", channel: "whatsapp" }
      ].each do |body|
        post "/site/evento", params: body, headers: BROWSER
        expect(response).to have_http_status(:no_content)
      end

      events = Ahoy::Event.where.not(name: "$view").order(:id)
      expect(events.map(&:name)).to eq(%w[click section scroll time video share])
      expect(events.map(&:visit_id).uniq).to eq([ visit.id ])
      expect(events.find_by(name: "video").properties).to include("action" => "play", "video" => "festa.mp4")
      expect(events.find_by(name: "scroll").properties["depth"]).to eq(50)
    end

    it "descarta o que não está na lista" do
      get "/", headers: BROWSER
      post "/site/evento", params: { name: "click", target: "hack" }, headers: BROWSER
      post "/site/evento", params: { name: "$view", page: "/x" }, headers: BROWSER
      post "/site/evento", params: { name: "qualquer" }, headers: BROWSER
      post "/site/evento", params: { name: "time", seconds: "99999" }, headers: BROWSER
      expect(response).to have_http_status(:no_content)
      expect(Ahoy::Event.pluck(:name)).to eq([ "$view" ])
    end

    it "desligada, responde 204 e não grava" do
      AppConfig.set("visits_enabled", false)
      post "/site/evento", params: { name: "click", target: "ios" }, headers: BROWSER
      expect(response).to have_http_status(:no_content)
      expect(Ahoy::Event.count).to eq(0)
    end
  end

  describe "links de divulgação e cadastro" do
    before { turn_on! }

    it "/l/<nome> leva à página com a marca e a visita fica ligada ao link" do
      link = SiteLink.create!(name: "Outdoor Salvador", kind: "outdoor", destination: "/instalar")
      expect(link.slug).to eq("outdoor-salvador")

      get "/l/outdoor-salvador", headers: BROWSER
      expect(response).to redirect_to("/instalar?utm_source=link&utm_medium=outdoor&utm_campaign=outdoor-salvador")

      get response.location, headers: BROWSER
      expect(Ahoy::Visit.sole).to have_attributes(source: "link", site_link_id: link.id)
    end

    it "link desconhecido vai para a página inicial" do
      get "/l/nao-existe", headers: BROWSER
      expect(response).to redirect_to(root_path)
    end

    it "não aceita destino fora do site" do
      expect(SiteLink.new(name: "x", destination: "//evil.com").valid?).to be(false)
      expect(SiteLink.new(name: "x", destination: "https://evil.com").tap(&:valid?).destination).to eq("/https://evil.com")
    end

    it "quem cria conta depois da visita aparece no resultado" do
      get "/", headers: BROWSER
      person = create(:user, plan: free_plan, onboarding_completed: true)
      sign_in person
      get "/discover_3d", headers: BROWSER
      expect(Ahoy::Visit.sole.user_id).to eq(person.id)

      get "/api/v1/admin/visits", params: { preset: "today" }, headers: admin_headers
      body = response.parsed_body
      expect(body["kpis"]).to include("visits" => 1, "signups" => 1)
      expect(body["funnel"].find { |s| s["key"] == "signup" }["count"]).to eq(1)
    end
  end

  describe "Central" do
    it "mostra os números do período, com comparação, e baixa a planilha" do
      turn_on!
      travel_to 3.days.ago do
        get "/?utm_source=share&utm_medium=whatsapp", headers: BROWSER
      end
      get "/", headers: BROWSER.merge("Referer" => "https://www.google.com/")
      post "/site/evento", params: { name: "click", page: "/", target: "android" }, headers: BROWSER

      get "/api/v1/admin/visits", params: { preset: "7d" }, headers: admin_headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body["kpis"]).to include("visits" => 2, "visits_prev" => 0)
      expect(body["sources"].map { |s| s["key"] }).to contain_exactly("share", "google")
      expect(body["shares"].find { |s| s["key"] == "whatsapp" }["visits"]).to eq(1)
      expect(body["clicks"].find { |c| c["key"] == "android" }["clicks"]).to eq(1)
      expect(body["devices"].find { |d| d["key"] == "iphone" }["visits"]).to eq(2)
      expect(body["hours"]["grid"].flatten.sum).to eq(2)
      expect(body["settings"]).to include("enabled" => true, "available" => true)

      get "/api/v1/admin/visits/export", params: { preset: "7d" }, headers: admin_headers
      expect(response.media_type).to eq("text/csv")
      expect(response.body).to include("Origem;Visitas;Criaram conta", "Compartilhamento;1")

      get "/api/v1/admin/visits/today", headers: admin_headers
      expect(response.parsed_body).to include("visits" => 1, "enabled" => true)
    end

    it "só o dono liga, e só confirmando que a Política já fala da contagem" do
      content = create(:user, admin: true, admin_role: "content", plan: free_plan)
      patch "/api/v1/admin/visits/settings", params: { enabled: true, policy_updated: true }, headers: admin_headers(content)
      expect(response).to have_http_status(:forbidden)

      patch "/api/v1/admin/visits/settings", params: { enabled: true }, headers: admin_headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(SiteVisits.enabled?).to be(false)

      patch "/api/v1/admin/visits/settings", params: { enabled: true, policy_updated: true }, headers: admin_headers
      expect(response).to have_http_status(:ok)
      expect(SiteVisits.enabled?).to be(true)
      expect(AdminLog.where(action: "visits_toggled").count).to eq(1)
    end

    it "Conteúdo do site vê Visitas; Financeiro não" do
      content = create(:user, admin: true, admin_role: "content", plan: free_plan)
      finance = create(:user, admin: true, admin_role: "finance", plan: free_plan)
      get "/api/v1/admin/visits", headers: admin_headers(content)
      expect(response).to have_http_status(:ok)
      get "/api/v1/admin/visits", headers: admin_headers(finance)
      expect(response).to have_http_status(:forbidden)
    end

    it "cria link com QR Code e desliga" do
      post "/api/v1/admin/visits/links", params: { link: { name: "Bio do Instagram", kind: "instagram" } }, headers: admin_headers
      expect(response).to have_http_status(:created)
      link = response.parsed_body["link"]
      expect(link).to include("slug" => "bio-do-instagram", "kind_label" => "Instagram", "active" => true)
      expect(link["url"]).to end_with("/l/bio-do-instagram")
      expect(link["qr_svg"]).to include("<svg")

      patch "/api/v1/admin/visits/links/#{link['id']}", params: { link: { active: false } }, headers: admin_headers
      expect(SiteLink.find(link["id"]).active).to be(false)
      get "/l/bio-do-instagram", headers: BROWSER
      expect(response).to redirect_to(root_path)
    end
  end
end
