require "rails_helper"

# Editar site (etapa 5 do documento "GeoMatch painel do ADM 2"): textos, fotos, vídeo,
# perguntas, depoimentos, seções e faixa do topo editados na Central, com rascunho, prévia,
# publicação, histórico e "voltar à versão anterior". A página nunca fica vazia.
RSpec.describe "Editar site", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  BROWSER_UA = { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148" }.freeze
  JPEG = Rails.root.join("app/assets/images/geomatch/site-pessoa-1.jpg").binread.freeze
  MP4 = ("\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".b + ("\x00".b * 64)).freeze

  let!(:free_plan) { create(:plan, :free) }
  let!(:owner) { create(:user, admin: true, admin_role: "owner", plan: free_plan, onboarding_completed: true) }
  let(:samuel) { create(:user, admin: true, admin_role: "content", plan: free_plan, onboarding_completed: true, username: "Samuel") }

  def admin_headers(user = owner)
    { "Authorization" => "Bearer #{JwtService.encode({ sub: user.id, scope: "admin", mfa: true })}", "Accept" => "application/json" }
  end

  def json
    JSON.parse(response.body)
  end

  def content
    get "/api/v1/admin/site", headers: admin_headers
    json["content"]
  end

  def save!(data, user = owner)
    put "/api/v1/admin/site/draft", params: { content: data }, headers: admin_headers(user), as: :json
    expect(response).to have_http_status(:ok), response.body
  end

  def publish!(user = owner, note: nil)
    post "/api/v1/admin/site/publish", params: { note: note }, headers: admin_headers(user), as: :json
    expect(response).to have_http_status(:ok), response.body
  end

  def landing
    get "/", headers: BROWSER_UA
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body)
  end

  def upload(kind, bytes, type, name, user = owner, **extra)
    file = Rack::Test::UploadedFile.new(StringIO.new(bytes), type, true, original_filename: name)
    post "/api/v1/admin/site/assets", params: { kind: kind, file: file, **extra }, headers: admin_headers(user)
  end

  it "sem nada publicado, a página é a de sempre (textos padrão, título travado)" do
    doc = landing
    expect(doc.at("h1.display").inner_html).to eq('Veja quem está <span class="hl">aqui agora.</span>')
    expect(doc.at(".hero-sub").inner_html).to include("<strong>300 metros</strong>")
    expect(doc.css(".testi-card").size).to eq(8)
    expect(doc.css(".faq details").size).to eq(13)
    expect(doc.text).to include("No plano grátis, são 3 mensagens por dia").or include("mensagens por dia")
    expect(doc.at(".site-banner")).to be_nil
    expect(doc.at("video")).to be_nil
  end

  it "o rascunho não muda o site; a prévia mostra o rascunho, mesmo para quem está logado" do
    data = content
    data["hero"]["sub"] = "Texto novo do *topo*."
    save!(data)

    expect(landing.at(".hero-sub").text).to include("300 metros")

    post "/api/v1/admin/site/preview", headers: admin_headers, as: :json
    url = json["url"]
    sign_in owner
    get url, headers: BROWSER_UA
    expect(response).to have_http_status(:ok)
    expect(response.headers["X-Robots-Tag"]).to include("noindex")
    doc = Nokogiri::HTML(response.body)
    expect(doc.at(".hero-sub").inner_html).to eq('Texto novo do <span class="hl">topo</span>.')
    expect(doc.at(".site-preview-bar")).to be_present

    get "/?site_preview=adulterado", headers: BROWSER_UA
    expect(response).to redirect_to(discover_3d_path)
  end

  it "publicado: troca o texto com destaque e negrito, sempre escapado, e corta no limite" do
    data = content
    data["como_funciona"]["title"] = "Fácil *demais.* <script>alert(1)</script>"
    data["como_funciona"]["steps"][0]["text"] = "**Abra** o mapa.\nE pronto."
    data["hero"]["support"] = "x" * 900
    data["hero"]["h1"] = "Não pode"
    save!(data)
    publish!

    doc = landing
    h2 = doc.css("h2.display").find { |h| h.text.include?("Fácil") }
    expect(h2.inner_html).to include('<span class="hl-ink">demais.</span>')
    expect(h2.inner_html).to include("&lt;script&gt;")
    expect(doc.css("script").map(&:text).join).not_to include("alert(1)")
    expect(doc.at(".step-card p").inner_html).to eq("<strong>Abra</strong> o mapa.<br>E pronto.")
    expect(doc.at(".hero-support").text.length).to eq(SiteContent.limits["hero.support"])
    expect(doc.at("h1.display").text).to eq("Veja quem está aqui agora.")
    expect(SiteVersion.current.content["hero"].keys).to contain_exactly("support")
  end

  it "esconde e reordena seções, perguntas e depoimentos; cria pergunta nova" do
    data = content
    data["sections"] = data["sections"].reverse
    data["sections"].find { |s| s["key"] == "historia" }["visible"] = false
    data["perguntas"]["items"].first["visible"] = false
    data["perguntas"]["items"] << { "question" => "Pergunta nova?", "answer" => "Resposta nova.", "open" => false, "visible" => true }
    data["depoimentos"]["items"] = data["depoimentos"]["items"].reverse
    save!(data)
    publish!

    doc = landing
    labels = doc.css("section[data-screen-label], section[id]").map { |s| s["data-screen-label"] || s["id"] }
    expect(labels).not_to include("Nossa história")
    expect(labels.index("empresas")).to be < labels.index("Como funciona")
    expect(labels.first).to eq("Hero")
    expect(labels.last).to eq("CTA Final")
    summaries = doc.css(".faq summary").map(&:text)
    expect(summaries).not_to include("Preciso pagar para usar?")
    expect(summaries.last).to eq("Pergunta nova?")
    expect(doc.at(".testi-grid .testi-card strong").text).to eq("Thiago A., 26 anos")
  end

  it "faixa do topo: liga, desliga sozinha depois da data de fim e só aceita link do site ou https" do
    data = content
    data["banner"] = { "enabled" => true, "text" => "Festa *hoje*", "link_label" => "Ver", "link_url" => "javascript:alert(1)", "ends_at" => "2027-01-10" }
    save!(data)
    publish!

    travel_to Time.zone.parse("2027-01-10 22:00") do
      bar = landing.at(".site-banner")
      expect(bar.text).to include("Festa hoje")
      expect(bar.at("a")).to be_nil
    end
    travel_to Time.zone.parse("2027-01-12 12:00") do
      expect(landing.at(".site-banner")).to be_nil
    end
  end

  it "fotos e vídeo: envio com limite, capa e a página só baixa o vídeo no play" do
    upload("image", "não é imagem", "text/plain", "x.txt")
    expect(response).to have_http_status(:unprocessable_entity)

    upload("image", JPEG, "image/jpeg", "tela.jpg", width: 150, height: 150)
    expect(response).to have_http_status(:created)
    photo = json["asset"]
    expect(photo["small"]).to be(true)

    stub_const("SiteAsset::VIDEO_MAX", 10.bytes)
    upload("video", MP4, "video/mp4", "grande.mp4")
    expect(response).to have_http_status(:unprocessable_entity)
    expect(json["error"]).to include("MB")
  end

  # Aceite do documento: "Samuel trocou uma foto, um texto e um vídeo, viu a prévia, publicou e depois desfez."
  it "Samuel troca foto, texto e vídeo, vê a prévia, publica e depois desfaz" do
    save!(content) # versão de partida
    publish!

    upload("image", JPEG, "image/jpeg", "mapa.jpg", samuel, width: 780, height: 1688)
    photo = json["asset"]
    poster = Rack::Test::UploadedFile.new(StringIO.new(JPEG), "image/jpeg", true, original_filename: "capa.jpg")
    upload("video", MP4, "video/mp4", "video.mp4", samuel, poster: poster)
    video = json["asset"]
    expect(video["poster_url"]).to be_present

    get "/api/v1/admin/site", headers: admin_headers(samuel)
    data = json["content"]
    data["conheca_app"]["rows"][0]["image"] = photo["id"]
    data["conheca_app"]["rows"][0]["title"] = "O mapa ao vivo"
    data["video"] = { "asset_id" => video["id"], "after" => "como_funciona", "title" => "Veja *funcionando*" }
    save!(data, samuel)

    post "/api/v1/admin/site/preview", headers: admin_headers(samuel), as: :json
    get json["url"], headers: BROWSER_UA
    expect(response.body).to include("O mapa ao vivo")

    publish!(samuel, note: "Foto, texto e vídeo novos")
    doc = landing
    expect(doc.at(".feature-row img")["src"]).to eq(photo["url"])
    expect(doc.at(".feature-row h3").text).to eq("O mapa ao vivo")
    vid = doc.at("section.site-video video")
    expect(vid["preload"]).to eq("none")
    expect(vid["poster"]).to eq(video["poster_url"])
    labels = doc.css("section[data-screen-label]").map { |s| s["data-screen-label"] }
    expect(labels.index("Vídeo")).to eq(labels.index("Como funciona") + 1)

    get "/api/v1/admin/site/history", headers: admin_headers(samuel)
    latest, previous = json["versions"]
    expect(latest["published_by"]["name"]).to eq("Samuel")
    expect(latest["note"]).to eq("Foto, texto e vídeo novos")
    expect(latest["changes"]).to include("conheca_app.rows.0.image", "conheca_app.rows.0.title", "video.asset_id")

    post "/api/v1/admin/site/restore/#{previous["id"]}", headers: admin_headers(samuel), as: :json
    expect(response).to have_http_status(:ok)
    doc = landing
    expect(doc.at(".feature-row h3").text).to eq("O mapa que conecta de verdade")
    expect(doc.at("video")).to be_nil

    actions = AdminLog.where(admin_id: samuel.id).pluck(:action)
    expect(actions).to include("site_asset_uploaded", "site_draft_saved", "site_preview_opened", "site_published", "site_restored")
  end

  it "se o conteúdo publicado quebrar uma seção, ela volta aos textos padrão (nunca página vazia)" do
    data = content
    data["perguntas"]["title"] = "Dúvidas *aqui*"
    save!(data)
    publish!

    allow_any_instance_of(SiteContent::Page).to receive(:visible_items).and_wrap_original do |m, *args|
      raise "quebrou" unless m.receiver.defaults?

      m.call(*args)
    end
    doc = landing
    expect(doc.css(".faq details").size).to eq(13)
    expect(doc.at("#perguntas h2").text).to eq("Ficou com dúvida?")
    expect(doc.css(".testi-card").size).to eq(8)
  end

  it "não publica rascunho que não abre na página" do
    save!(content.merge("hero" => content["hero"].merge("sub" => "Novo")))
    allow(SiteContent).to receive(:render_error).and_return("NoMethodError: x")
    post "/api/v1/admin/site/publish", headers: admin_headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(SiteVersion.current).to be_nil
  end

  it "sem as tabelas: a Central avisa e a página continua a de sempre" do
    allow(SiteVersion).to receive(:available?).and_return(false)
    get "/api/v1/admin/site", headers: admin_headers
    expect(response).to have_http_status(:service_unavailable)
    expect(json["error"]).to include("20261229190000")
    expect(landing.css(".testi-card").size).to eq(8)
  end

  it "papel: conteúdo do site entra; atendimento não" do
    get "/api/v1/admin/site", headers: admin_headers(samuel)
    expect(response).to have_http_status(:ok)
    expect(json["limits"]["hero.sub"]).to be >= 200
    expect(json["defaults"]["hero"]).not_to have_key("title")

    support = create(:user, admin: true, admin_role: "support", plan: free_plan, onboarding_completed: true)
    put "/api/v1/admin/site/draft", params: { content: {} }, headers: admin_headers(support), as: :json
    expect(response).to have_http_status(:forbidden)
  end
end
