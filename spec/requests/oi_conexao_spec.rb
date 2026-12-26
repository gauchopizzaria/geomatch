require "rails_helper"

# Passo a passo das telas novas (oi de 24 horas, conexão, distância, laço de lugar).
# Cenários do "Como testar" do documento.
RSpec.describe "Oi e conexão", type: :request do
  let(:plan) { create(:plan, features: { "see_who_liked_me" => true, "likes_right_unlimited" => true }) }
  let(:me)   { create(:user, username: "Bruna Lima", onboarding_completed: true, plan: plan, latitude: -12.9714, longitude: -38.5014) }
  let(:felipe) do
    create(:user, username: "Felipe Alves", onboarding_completed: true, plan: plan, latitude: -12.9705, longitude: -38.5014) # ~100 m
  end
  let(:turbo) { { "ACCEPT" => "text/vnd.turbo-stream.html, text/html" } }

  before do
    allow(NotificationBroadcastJob).to receive(:perform_later)
    allow(PushNotificationJob).to receive(:perform_later)
  end

  def connection?(a, b)
    Match.where("(user_id = :a AND matched_user_id = :b) OR (user_id = :b AND matched_user_id = :a)", a: a.id, b: b.id).exists?
  end

  def give_oi(from:, to:)
    sign_in from, scope: :user
    post "/likes", params: { user_id: to.id }, headers: turbo
  end

  describe "conexão falsa (passo 1)" do
    it "quem pulou não vira conexão quando a outra pessoa dá oi" do
      Like.create!(liker: felipe, liked: me, is_like: false) # Felipe pulou

      give_oi(from: me, to: felipe)

      expect(connection?(me, felipe)).to be(false)
      expect(response.body).not_to include("Vocês se conectaram")
    end

    it "os dois dão oi dentro das 24 horas: conectam e os ois deixam de vencer" do
      give_oi(from: felipe, to: me)
      give_oi(from: me, to: felipe)

      expect(connection?(me, felipe)).to be(true)
      expect(response.body).to include("Vocês se conectaram")
      expect(Like.where(liker: [ me, felipe ], liked: [ me, felipe ]).pluck(:expires_at)).to all(be_nil)
    end
  end

  describe "oi de 24 horas (passo 2)" do
    it "o oi nasce com 24 horas e o Pular não vence" do
      oi = Like.create!(liker: me, liked: felipe)
      skip_like = Like.create!(liker: felipe, liked: me, is_like: false)

      expect(oi.expires_at).to be_within(5.seconds).of(24.hours.from_now)
      expect(skip_like.expires_at).to be_nil
    end

    it "oi vencido não conecta, some das abas e o perfil volta ao Início aceitando um oi novo" do
      old = Like.create!(liker: felipe, liked: me)
      Notification.create!(recipient: me, actor: felipe, action: "te deu um oi", notifiable: old)
      old.update_columns(created_at: 25.hours.ago, expires_at: 1.hour.ago)

      # Felipe não aparece em "Te deram oi"
      sign_in me, scope: :user
      get "/notifications"
      expect(response.body).not_to include("Felipe")

      # Meu oi agora não conecta com o oi vencido
      give_oi(from: me, to: felipe)
      expect(connection?(me, felipe)).to be(false)

      # Felipe volta a ver Bruna no Início (o oi vencido não a esconde mais)
      expect(felipe.discovery_ignored_ids).not_to include(me.id)
      expect(me.discovery_ignored_ids).to include(felipe.id) # o meu oi está valendo

      # Felipe dá um oi novo: troca o vencido (e a notificação velha) e conecta com o meu
      give_oi(from: felipe, to: me)
      expect(Like.exists?(old.id)).to be(false)
      expect(Notification.where(notifiable_type: "Like", notifiable_id: old.id.to_s)).to be_empty
      expect(connection?(me, felipe)).to be(true)
    end

    it "um oi valendo esconde o perfil do Início; vencido, não" do
      oi = Like.create!(liker: me, liked: felipe)
      expect(me.discovery_ignored_ids).to include(felipe.id)

      oi.update_columns(expires_at: 1.minute.ago)
      expect(me.discovery_ignored_ids).not_to include(felipe.id)
    end

    it "sem a coluna expires_at no banco (migração ainda não rodou): o oi não vence e o app segue" do
      allow(Like).to receive(:expiry?).and_return(false)
      Like.create!(liker: felipe, liked: me)

      give_oi(from: me, to: felipe)

      expect(response).to have_http_status(:ok)
      expect(connection?(me, felipe)).to be(true)
    end
  end

  describe "Início por distância (passo 3)" do
    def near(km_north, fresh: true)
      lat = -12.9714 + (km_north / 111.32)
      user = create(:user, onboarding_completed: true, latitude: lat, longitude: -38.5014)
      user.update_columns(last_location_updated_at: 3.days.ago) unless fresh
      user
    end

    it "mais perto primeiro: 200 m, depois 1 km, depois 5 km" do
      far   = near(5)
      mid   = near(1)
      close = near(0.2)
      service = AdvancedDiscoveryService.new(me)

      picks = []
      3.times do
        user, = service.find_next_eligible_user(picks.map(&:id), distance: 500)
        picks << user
      end

      expect(picks).to eq([ close, mid, far ])
    end

    it "posição de mais de 24 horas não entra nas faixas de distância" do
      stale = near(0.1, fresh: false)
      fresh = near(5)

      user, = AdvancedDiscoveryService.new(me).find_next_eligible_user([], distance: 500)

      expect(user).to eq(fresh)
      expect(stale.last_location_updated_at).to be < 24.hours.ago
    end

    it "a posição nova marca a hora; entrar no app não marca" do
      felipe.update_columns(last_location_updated_at: 3.days.ago)

      sign_in felipe, scope: :user
      post "/users/sign_in", params: { user: { email: felipe.email, password: "password123" } }
      expect(felipe.reload.last_location_updated_at).to be < 24.hours.ago

      felipe.update!(latitude: -12.9800, longitude: -38.5100)
      expect(felipe.reload.last_location_updated_at).to be > 1.minute.ago
    end
  end

  describe "laço de lugar no aviso de conexão (passo 4)" do
    def nominatim(neighborhood:, city:, state:, uf:)
      double(suburb: neighborhood, neighbourhood: nil, city: city, state: state,
             address_data: { "ISO3166-2-lvl4" => "BR-#{uf}" })
    end

    before { Rails.cache.clear }

    it "menos de 300 metros: sem consultar o mapa" do
      expect(Geocoder).not_to receive(:search)
      give_oi(from: felipe, to: me)
      give_oi(from: me, to: felipe)

      expect(response.body).to include("Vocês estão a menos de 300 metros", "Bem pertinho, agora")
      expect(Match.last.place_kind).to eq("nearby")

      # Animação nova: fotos mais juntas (nearby), pin no meio e ondas — sem o coração antigo
      page = Nokogiri::HTML(response.body.scan(%r{<template>(.*?)</template>}m).flatten.join)
      expect(page.at_css(".gm-match")["class"]).to include("gm-match--nearby")
      expect(page.at_css(".gm-match__pin img")["src"]).to include("pin-geomatch")
      expect(page.css(".gm-match__wave").size).to eq(2)
      expect(page.at_css(".gm-match__line")).to be_present
      expect(page.at_css(".gm-match__center-heart, .gm-match__floater")).to be_nil
    end

    it "mesmo bairro, mesma cidade e mesmo estado pela posição de agora" do
      felipe.update!(latitude: -12.9900, longitude: -38.5014) # ~2 km
      barra = nominatim(neighborhood: "Barra", city: "Salvador", state: "Bahia", uf: "BA")
      allow(Geocoder).to receive(:search).and_return([ barra ])

      expect(ConnectionPlace.resolve(me, felipe).to_h).to eq(kind: "neighborhood", name: "Barra, Salvador")

      Rails.cache.clear
      ondina = nominatim(neighborhood: "Ondina", city: "Salvador", state: "Bahia", uf: "BA")
      allow(Geocoder).to receive(:search).and_return([ barra ], [ ondina ])
      expect(ConnectionPlace.resolve(me, felipe).to_h).to eq(kind: "city", name: "Salvador, BA")

      Rails.cache.clear
      feira = nominatim(neighborhood: "Centro", city: "Feira de Santana", state: "Bahia", uf: "BA")
      allow(Geocoder).to receive(:search).and_return([ barra ], [ feira ])
      expect(ConnectionPlace.resolve(me, felipe).to_h).to eq(kind: "state", name: "Bahia")
    end

    it "textos do aviso: cidade" do
      felipe.update!(latitude: -12.9900, longitude: -38.5014)
      allow(Geocoder).to receive(:search).and_return(
        [ nominatim(neighborhood: "Barra", city: "Salvador", state: "Bahia", uf: "BA") ],
        [ nominatim(neighborhood: "Ondina", city: "Salvador", state: "Bahia", uf: "BA") ]
      )
      give_oi(from: felipe, to: me)
      give_oi(from: me, to: felipe)

      expect(response.body).to include("Vocês estão na mesma cidade hoje", "Salvador, BA")
      expect(response.body).to include("gm-match--city")
    end

    it "localização desligada, modo oculto ou posição velha: só \"Vocês se conectaram\"" do
      felipe.update_columns(share_location: false)
      expect(ConnectionPlace.resolve(me, felipe)).to be_nil

      felipe.update_columns(share_location: true, invisible: true)
      expect(ConnectionPlace.resolve(me, felipe)).to be_nil

      felipe.update_columns(invisible: false, last_location_updated_at: 2.days.ago)
      expect(ConnectionPlace.resolve(me, felipe)).to be_nil

      give_oi(from: felipe, to: me)
      give_oi(from: me, to: felipe)
      page = Nokogiri::HTML(response.body.scan(%r{<template>(.*?)</template>}m).flatten.join)
      expect(page.at_css(".gm-match__title").text).to eq("Vocês se conectaram")
      expect(page.at_css(".gm-match__place")).to be_nil
      expect(page.at_css(".gm-match")["class"]).to include("gm-match--none")
    end

    it "mapa fora do ar: aviso só com o título, sem quebrar a conexão" do
      felipe.update!(latitude: -12.9900, longitude: -38.5014)
      allow(Geocoder).to receive(:search).and_raise(Timeout::Error)

      give_oi(from: felipe, to: me)
      give_oi(from: me, to: felipe)

      expect(connection?(me, felipe)).to be(true)
      expect(response.body).to include("Vocês se conectaram")
      page = Nokogiri::HTML(response.body.scan(%r{<template>(.*?)</template>}m).flatten.join)
      expect(page.at_css(".gm-match__place, .gm-match__place-detail")).to be_nil
      expect(page.at_css(".gm-match")["class"]).to include("gm-match--none")
    end
  end

  describe "laço de lugar em Mensagens (novas conexões)" do
    it "mostra a etiqueta curta e esconde se alguém desligar a localização depois" do
      Like.create!(liker: me, liked: felipe)
      Like.create!(liker: felipe, liked: me)
      match = Match.create!(user: me, matched_user: felipe, status: "matched")
      match.remember_place!(ConnectionPlace::Result.new(kind: "neighborhood", name: "Barra, Salvador"))

      sign_in me, scope: :user
      get "/matches"
      expect(Nokogiri::HTML(response.body).at_css(".recent-matches-section .match-place").text).to eq("Mesmo bairro")

      felipe.update_columns(share_location: false)
      get "/matches"
      expect(Nokogiri::HTML(response.body).at_css(".recent-matches-section .match-place")).to be_nil
    end
  end

  describe "Voltar é do Gold" do
    it "quem não é Gold recebe o painel de planos, e o perfil pulado continua pulado" do
      free = create(:user, onboarding_completed: true, plan: create(:plan, :free))
      Like.create!(liker: free, liked: felipe, is_like: false)

      sign_in free, scope: :user
      post "/lead/rewind", headers: turbo

      expect(response.body).to include(%(target="upgrade-modal-container"), "Voltar é do Gold")
      expect(Like.where(liker: free, liked: felipe, is_like: false)).to exist
    end

    it "Gold volta ao perfil pulado" do
      gold = create(:user, onboarding_completed: true, plan: create(:plan, features: { "rewind_profile" => true }))
      Like.create!(liker: gold, liked: felipe, is_like: false)

      sign_in gold, scope: :user
      post "/lead/rewind", headers: turbo

      expect(Like.where(liker: gold, liked: felipe)).to be_empty
    end
  end

  describe "aviso \"Oi enviado\" no Início (passo 5)" do
    it "depois do oi pelo Início, mostra o aviso com o nome e o link para Ois enviados" do
      sign_in me, scope: :user
      post "/likes", params: { user_id: felipe.id }

      follow_redirect!
      page = Nokogiri::HTML(response.body)
      banner = page.at_css(".oi-sent-banner")

      expect(banner.text.squish).to include("Oi enviado para Felipe", "Vale por 24 horas")
      expect(banner.at_css("a")["href"]).to eq("/notifications?aba=enviados")
      expect(page.css(".toast").map(&:text).join).not_to include("Felipe") # o flash não vira toast genérico
    end
  end
end
