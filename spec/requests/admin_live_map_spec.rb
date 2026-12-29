require "rails_helper"

# Item 1 do documento do painel do ADM 2: o Mapa ao vivo mostra só quem está no mapa
# agora, com a mesma regra do app (User.on_map_now); um só significado de "online".
RSpec.describe "Central · Mapa ao vivo", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:admin) { create(:user, admin: true, plan: free_plan) }
  let(:headers) { { "Authorization" => "Bearer #{JwtService.encode(sub: admin.id, scope: 'admin', mfa: true)}", "Accept" => "application/json" } }

  def person(at:, **attrs)
    create(:user, { plan: free_plan, latitude: -14.78, longitude: -39.28, share_location: true }.merge(attrs)).tap do |u|
      u.update_columns(last_location_updated_at: at, last_seen_at: at)
    end
  end

  it "conta só quem está no mapa agora; ocultos, banidos, localização desligada e posição velha ficam de fora" do
    now     = person(at: 1.minute.ago)
    old     = person(at: 3.days.ago)        # Ana fechou o app na segunda
    hidden  = person(at: 1.minute.ago, invisible: true)
    banned  = person(at: 1.minute.ago).tap { |u| u.update_columns(banned_at: Time.current) }
    no_loc  = person(at: 1.minute.ago).tap { |u| u.update_columns(share_location: false) }

    get "/api/v1/admin/live_map", headers: headers
    body = response.parsed_body
    expect(body["on_map_count"]).to eq(1)
    expect(body["users"].map { |u| u["id"] }).to eq([ now.id ])

    get "/api/v1/admin/live_map", params: { recent: 1 }, headers: headers
    body = response.parsed_body
    expect(body["on_map_count"]).to eq(1)
    ids = body["users"].map { |u| u["id"] }
    expect(ids).to contain_exactly(now.id, old.id)
    expect(body["users"].find { |u| u["id"] == old.id }).to include("on_map" => false)
    expect(ids).not_to include(hidden.id, banned.id, no_loc.id)
  end

  it "a descoberta do app usa a mesma regra" do
    me = person(at: 1.minute.ago)
    visible = person(at: 1.minute.ago)
    person(at: 1.minute.ago).tap { |u| u.update_columns(banned_at: Time.current) }
    person(at: 10.minutes.ago)

    found = DiscoveryService.new(me).find_nearby_users.map { |u| u[:id] }
    expect(found).to eq([ visible.id ])
  end

  it "filtra por gênero com os rótulos do app" do
    woman = person(at: 1.minute.ago, gender: "Mulher")
    person(at: 1.minute.ago, gender: "Homem")
    get "/api/v1/admin/live_map", params: { gender: "female" }, headers: headers
    expect(response.parsed_body["users"].map { |u| u["id"] }).to eq([ woman.id ])
  end

  it "online é um só: 5 minutos" do
    expect(User::ONLINE_WINDOW).to eq(5.minutes)
    expect(User::MAP_FRESH_WINDOW).to eq(5.minutes)
  end
end
