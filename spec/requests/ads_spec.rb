require "rails_helper"

# Item 17 do painel do ADM 2: Anúncios (Central → Receita → Anúncios, Início e Mimos no app).
RSpec.describe "Anúncios (ADM 2, item 17)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  PNG_BYTES = ("\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x06\x00\x00\x00\x1F\x15\xC4\x89" \
               "\x00\x00\x00\rIDATx\x9Cc\xF8\xCF\xC0\xF0\x1F\x00\x05\x00\x01\xFF\x89\x99=\x1D\x00\x00\x00\x00IEND\xAEB`\x82").b

  let!(:free_plan) { create(:plan, :free) }
  let!(:plus) { create(:plan, code: "plus", name: "Plus", price_cents: 2290, features: { "unlimited_messages" => true }) }
  let!(:gold) do
    create(:plan, code: "gold", name: "Gold", price_cents: 5490,
                  features: { "unlimited_messages" => true, "allow_invisible" => true })
  end
  let!(:owner) { create(:user, admin: true, admin_role: "owner", onboarding_completed: true) }
  let(:headers) { { "Authorization" => "Bearer #{JwtService.encode(sub: owner.id, scope: 'admin', mfa: true)}" } }
  let(:me) do
    create(:user, onboarding_completed: true, plan: free_plan, interested_in: "Mulher", latitude: -12.9714, longitude: -38.5014,
                  birthdate: 30.years.ago.to_date).tap { |u| u.update_columns(city: "Salvador") }
  end

  # A cidade de teste não pode sair para o Nominatim
  before { allow(Geocoder).to receive(:search).and_return([]) }

  def upload(bytes = PNG_BYTES, type = "image/png", name = "anuncio.png")
    file = Tempfile.new([ "anuncio", File.extname(name) ], binmode: true)
    file.write(bytes)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, type, true, original_filename: name)
  end

  def make_ad(attrs = {})
    ad = Ad.new({ brand: "Bar do Porto", title: "Chopp em dobro", phrase: "Chama pra um chopp.", instagram: "@bardoporto",
                  placement: "home", plan_codes: %w[free plus gold] }.merge(attrs))
    ad.media.attach(io: StringIO.new(PNG_BYTES), filename: "a.png", content_type: "image/png")
    ad.media_kind ||= "image"
    ad.save!
    ad
  end

  def person
    create(:user, onboarding_completed: true, plan: free_plan, gender: "Mulher",
                  birthdate: 26.years.ago.to_date, latitude: -12.9705, longitude: -38.5014)
  end

  def swipes(user, count)
    count.times { AdSlot.record_swipe!(user) }
    user.reload
  end

  describe "Ad (campos e botões)" do
    it "só mostra os botões preenchidos, com o site em destaque" do
      ad = make_ad(site_url: "https://bar.com.br/oferta", instagram: "bardoporto", whatsapp: "(73) 99999-0000")
      expect(ad.buttons.map { |b| b[:key] }).to eq(%w[site instagram whatsapp])
      expect(ad.highlight_button[:label]).to eq("Ver oferta")
      expect(ad.buttons.last[:url]).to eq("https://wa.me/5573999990000")

      only_insta = make_ad(instagram: "https://instagram.com/bardoporto/")
      expect(only_insta.buttons).to eq([ { key: "instagram", label: "Instagram", url: "https://instagram.com/bardoporto" } ])
    end

    it "confere site com https, nome do Instagram, WhatsApp com DDD e vídeo até 90 s" do
      expect { make_ad(site_url: "http://bar.com") }.to raise_error(ActiveRecord::RecordInvalid, /https/)
      expect { make_ad(instagram: "bar do porto!") }.to raise_error(ActiveRecord::RecordInvalid, /Instagram/)
      expect { make_ad(whatsapp: "9999-0000") }.to raise_error(ActiveRecord::RecordInvalid, /DDD/)
      expect { make_ad(media_kind: "video", video_seconds: 91) }.to raise_error(ActiveRecord::RecordInvalid, /90 segundos/)
      expect(make_ad(media_kind: "video", video_seconds: 90)).to be_persisted
    end
  end

  describe "Início: 1 anúncio a cada 13 pessoas passadas, até 3 a cada 5 h" do
    before { make_ad }

    it "entra depois da 13ª, 26ª e 39ª pessoa e para no 3º" do
      expect(AdSlot.home_ad_for(swipes(me, 12))).to be_nil
      expect(AdSlot.home_ad_for(swipes(me, 1))).to be_present
      expect(AdSlot.home_ad_for(me.reload)).to be_nil # já viu o desta volta
      expect(AdSlot.home_ad_for(swipes(me, 13))).to be_present
      expect(AdSlot.home_ad_for(swipes(me, 13))).to be_present
      expect(AdSlot.home_ad_for(swipes(me, 13))).to be_nil # máximo de 3 em 5 horas
    end

    it "o contador volta ao zero depois de 5 horas" do
      swipes(me, 12)
      travel_to(5.hours.from_now + 1.minute) do
        expect(AdSlot.home_ad_for(swipes(me, 1))).to be_nil
        expect(AdSlot.home_ad_for(swipes(me, 12))).to be_present
      end
    end

    it "os números mudam pela Central sem versão nova" do
      AppConfig.update_app_settings!("ads_every_people" => 2)
      expect(AdSlot.home_ad_for(swipes(me, 2))).to be_present
    end

    it "Gold que ocultou não vê; se o Gold vencer, os anúncios voltam" do
      me.update_columns(plan_id: gold.id, premium_until: 10.days.from_now)
      expect(AdSlot.home_ad_for(swipes(me, 13))).to be_nil

      me.update_columns(premium_until: 1.day.ago)
      me.reload.downgrade_to_free! # ExpireSubscriptionsJob
      expect(AdSlot.home_ad_for(me.reload)).to be_present
    end

    it "respeita plano, cidade e idade" do
      Ad.update_all(plan_codes: [ "plus" ])
      expect(AdSlot.home_ad_for(swipes(me, 13))).to be_nil
      Ad.update_all(plan_codes: %w[free], city: "Itabuna")
      expect(AdSlot.home_ad_for(me.reload)).to be_nil
      Ad.update_all(city: "salvador", min_age: 30)
      me.update_columns(birthdate: 25.years.ago.to_date)
      expect(AdSlot.home_ad_for(me.reload)).to be_nil
    end

    it "pausado, fora das datas ou tirado do ar não aparece" do
      Ad.update_all(active: false)
      expect(AdSlot.home_ad_for(swipes(me, 13))).to be_nil
      Ad.update_all(active: true, starts_at: 1.day.from_now)
      expect(AdSlot.home_ad_for(me.reload)).to be_nil
    end

    it "na tela: 'Dar um oi' e 'Pular' contam; o anúncio vem com Patrocinado e a pessoa guardada atrás" do
      sign_in me, scope: :user
      others = Array.new(14) { person }
      others.first(6).each { |u| post "/likes", params: { user_id: u.id } }
      others[6, 7].each { |u| post "/lead/reject", params: { user_id: u.id }, headers: { "Accept" => "text/vnd.turbo-stream.html" } }
      expect(me.reload.ad_swipes_count).to eq(13)

      # O 13º "Pular" já traz o anúncio no lugar da próxima pessoa
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".ad-home .ad-tag").text).to eq("Patrocinado")
      expect(page.at_css(".ad-home .ad-skip")["disabled"]).to be_present
      expect(page.at_css(".ad-home .ad-gold")["href"]).to eq("https://instagram.com/bardoporto")
      expect(page.at_css("[data-ad-next]").has_attribute?("hidden")).to be(true)
      expect(page.at_css("[data-ad-next] .lead-card")).to be_present
      expect(me.reload.likes_count.to_i).to eq(6) # o anúncio não gasta oi

      get "/lead" # já viu o desta volta: agora vem a pessoa
      expect(response.body).not_to include("ad-home")
      expect(response.body).to include("lead-card")
    end

    it "do mapa e do perfil não conta como pessoa passada" do
      sign_in me, scope: :user
      u = person
      post "/lead/reject", params: { user_id: u.id, source: "map" }
      expect(me.reload.ad_swipes_count).to eq(0)
    end
  end

  describe "Mimos: 1 anúncio fixo no topo" do
    it "aparece sempre, com 'Mandar p/' só para quem já está conectado" do
      make_ad(placement: "mimos", site_url: "https://bar.com.br", share_button: true)
      friend = person
      Match.create!(user_id: [ me.id, friend.id ].min, matched_user_id: [ me.id, friend.id ].max, status: "matched")
      sign_in me, scope: :user

      2.times do
        get "/mimos/catalogo", params: { receiver_id: friend.id }
        page = Nokogiri::HTML(response.body)
        expect(page.at_css(".ad-mimos .ad-tag").text).to eq("Patrocinado")
        expect(page.at_css(".ms-chip--partner")).to be_present
        expect(page.text).to include("Mandar p/ #{friend.display_name.split.first}")
      end
      expect(me.reload.ads_shown_count.to_i).to eq(0) # não entra na conta dos 3 do Início

      stranger = person
      get "/mimos/catalogo", params: { receiver_id: stranger.id }
      expect(response.body).not_to include("Mandar p/")
    end
  end

  describe "contadores e Mandar p/ Fulano" do
    it "conta vezes que apareceu e toques por botão, e manda o anúncio na conversa" do
      ad = make_ad(placement: "mimos", site_url: "https://bar.com.br", share_button: true)
      friend = person
      match = Match.create!(user_id: [ me.id, friend.id ].min, matched_user_id: [ me.id, friend.id ].max, status: "matched")
      allow(MatchChannel).to receive(:broadcast_to)
      allow(PushNotificationJob).to receive(:perform_later)
      sign_in me, scope: :user

      post "/anuncios/#{ad.id}/visto"
      post "/anuncios/#{ad.id}/toque", params: { button: "site" }
      post "/anuncios/#{ad.id}/toque", params: { button: "hack" }
      expect(response).to have_http_status(:no_content)
      expect(ad.reload.impressions_count).to eq(1)
      expect(ad.clicks).to include("site" => 1, "instagram" => 0)

      post "/anuncios/#{ad.id}/mandar", params: { receiver_id: friend.id }, as: :json
      expect(response).to have_http_status(:ok)
      expect(match.messages.last.content).to include("https://bar.com.br")
      expect(ad.reload.clicks["share"]).to eq(1)

      post "/anuncios/#{ad.id}/mandar", params: { receiver_id: person.id }, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "Mandar para a pessoa é opcional (Lógica dos anúncios, item 5)" do
    it "só aparece nos Mimos quando marcado na Central; no Início nunca" do
      friend = person
      Match.create!(user_id: [ me.id, friend.id ].min, matched_user_id: [ me.id, friend.id ].max, status: "matched")
      ad = make_ad(placement: "mimos", site_url: "https://bar.com.br")
      expect(ad.share_button).to be(false) # anúncio novo nasce sem o botão
      sign_in me, scope: :user

      get "/mimos/catalogo", params: { receiver_id: friend.id }
      expect(response.body).to include("Parceiro GeoMatch")
      expect(response.body).not_to include("Mandar p/")
      post "/anuncios/#{ad.id}/mandar", params: { receiver_id: friend.id }, as: :json
      expect(response).to have_http_status(:unprocessable_entity)

      expect(make_ad(placement: "home", share_button: true).offers_share?).to be(false)
    end

    it "a Central liga e desliga o botão" do
      ad = make_ad(placement: "mimos")
      patch "/api/v1/admin/ads/#{ad.id}", params: { ad: { share_button: true } }, headers: headers, as: :json
      expect(response.parsed_body.dig("ad", "share_button")).to be(true)
      expect(ad.reload.offers_share?).to be(true)
    end
  end

  describe "Central → Anúncios" do
    it "cria com imagem, muda, pausa e tira do ar, tudo na Auditoria" do
      post "/api/v1/admin/ads", params: { ad: { brand: "Perfumaria Lis", title: "Perfume do mês", site_url: "https://lis.com.br",
                                                instagram: "@lis", placement: "home", plan_codes: %w[free plus], media: upload } },
                                headers: headers
      expect(response).to have_http_status(:created)
      body = response.parsed_body["ad"]
      expect(body["buttons"].map { |b| b["key"] }).to eq(%w[site instagram])
      expect(body["status"]).to eq("live")
      expect(body["media_url"]).to be_present

      patch "/api/v1/admin/ads/#{body['id']}", params: { ad: { active: false } }, headers: headers, as: :json
      expect(Ad.find(body["id"]).active).to be(false)

      delete "/api/v1/admin/ads/#{body['id']}", headers: headers
      expect(Ad.find(body["id"]).archived_at).to be_present
      expect(AdminLog.where(action: %w[ad_created ad_updated ad_removed]).count).to eq(3)

      get "/api/v1/admin/ads", headers: headers
      expect(response.parsed_body["ads"]).to be_empty
    end

    it "recusa sem imagem e com site sem https" do
      post "/api/v1/admin/ads", params: { ad: { brand: "X", title: "Y", placement: "home", plan_codes: %w[free] } }, headers: headers
      expect(response.parsed_body["error"]).to include("imagem ou o vídeo")
      post "/api/v1/admin/ads", params: { ad: { brand: "X", title: "Y", site_url: "http://x.com", placement: "home", plan_codes: %w[free], media: upload } }, headers: headers
      expect(response.parsed_body["error"]).to include("https")
    end

    it "muda os números 13, 3 e 5 s" do
      patch "/api/v1/admin/ads/settings", params: { settings: { ads_every_people: 10, ads_max_per_window: 2, ads_skip_seconds: 4 } }, headers: headers, as: :json
      expect(response.parsed_body["settings"]).to eq("ads_every_people" => 10, "ads_max_per_window" => 2, "ads_skip_seconds" => 4)
      patch "/api/v1/admin/ads/settings", params: { settings: { ads_skip_seconds: 99 } }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "o Atendimento não abre Anúncios" do
      support = create(:user, admin: true, admin_role: "support", onboarding_completed: true)
      get "/api/v1/admin/ads", headers: { "Authorization" => "Bearer #{JwtService.encode(sub: support.id, scope: 'admin', mfa: true)}" }
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "Cidade \"todas\" vale como todas as cidades" do
    it "não filtra, nem no anúncio já gravado assim, e limpa ao salvar" do
      ad = make_ad(placement: "mimos")
      ad.update_columns(city: "todas") # gravado antes da regra
      expect(ad.reload.targets?(me)).to be(true)
      expect(AdSlot.mimos_ad_for(me)).to eq(ad)

      ad.update!(title: "Seja Gold")
      expect(ad.reload.city).to be_nil
      expect(make_ad(city: " Todas as cidades ").city).to be_nil
      expect(make_ad(city: "Itabuna").city).to eq("Itabuna")
    end
  end

  describe "Central → Por que não aparece?" do
    def diagnose(query)
      get "/api/v1/admin/ads/diagnose", params: { q: query }, headers: headers
      response.parsed_body
    end

    it "explica a vez no Início e o público de cada anúncio, sem mexer no contador" do
      make_ad(title: "Só Itabuna", city: "Itabuna")
      make_ad(title: "Só Gold", plan_codes: %w[gold])
      make_ad(title: "Pausado", active: false)
      make_ad(title: "Mimos ok", placement: "mimos")
      swipes(me, 4)

      body = diagnose(me.email.upcase)
      expect(body["person"]).to include("id" => me.id, "plan_code" => "free", "city" => "Salvador")
      expect(body).to include("counter_ready" => true, "hidden" => false, "swipes" => 4, "shown" => 0)
      misses = body["ads"].to_h { |a| [ a["title"], a["misses"] ] }
      expect(misses["Só Itabuna"]).to eq([ "é só para Itabuna e a pessoa está em Salvador" ])
      expect(misses["Só Gold"]).to eq([ "não é para o plano Free" ])
      expect(misses["Pausado"]).to eq([ "está pausado" ])
      expect(misses["Mimos ok"]).to eq([])

      expect(me.reload.ad_swipes_count).to eq(4)
      expect(me.ads_shown_count).to eq(0)
      expect(diagnose(me.id.to_s)["person"]["id"]).to eq(me.id)
    end

    it "avisa o Gold com os anúncios ocultos e quem não existe" do
      me.update!(plan: gold)
      expect(diagnose(me.email)).to include("hidden" => true)

      get "/api/v1/admin/ads/diagnose", params: { q: "ninguem@nada.com" }, headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
