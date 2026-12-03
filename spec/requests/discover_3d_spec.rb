require "rails_helper"

RSpec.describe "Mapa (/discover_3d)", type: :request do
  let(:me) { create(:user, onboarding_completed: true, latitude: -12.9905, longitude: -38.456) }

  before { sign_in me, scope: :user }

  it "monta os controles do mockup que o map_3d.js usa" do
    get "/discover_3d"
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)

    expect(page.at_css(".radar-control-floating #range-value-text")).to be_present
    expect(page.at_css("#radar-range")["max"]).to eq("300")

    expect(page.css(".map-fab-container > .fab-button").map { |b| b["aria-label"] })
      .to eq([ "Visibilidade em tempo real", "Modo oculto", "Centralizar no meu local", "Busca por cidade" ])
    expect(page.at_css("#fab-live-tracking .icon-on")).to be_present
    expect(page.at_css("#fab-live-tracking .icon-off")).to be_present
    expect(page.at_css("#toggle-visibility-btn .eye-closed")["class"]).to include("hidden")
    expect(page.at_css(".fab-gallery")["href"]).to eq("/discover_3d/gallery")

    toast = page.at_css("#map-toast")
    expect(toast["hidden"]).not_to be_nil
    expect(toast.at_css(".map-toast__title")).to be_present
    expect(toast.at_css("button.map-toast__action")).to be_present
  end

  describe "POST /users/toggle_visibility (botão do olho)" do
    it "sem Gold responde 403 com upgrade_required — o mapa mostra o aviso \"Ver Gold\"" do
      post "/users/toggle_visibility", as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to include("upgrade_required" => true)
      expect(me.reload.invisible).to be_falsey
    end

    it "com Gold liga e desliga o modo oculto" do
      me.update!(plan: create(:plan, code: "gold", name: "Gold", features: { "allow_invisible" => true }))

      post "/users/toggle_visibility", as: :json
      expect(response.parsed_body).to include("invisible" => true)

      post "/users/toggle_visibility", as: :json
      expect(response.parsed_body).to include("invisible" => false)
    end

    describe "imediato (o botão já mudou na tela)" do
      let(:gold) { create(:plan, code: "gold", name: "Gold", features: { "allow_invisible" => true }) }
      let(:neighbor) do
        create(:user, onboarding_completed: true, latitude: -12.9906, longitude: -38.4561,
                      last_seen_at: Time.current, last_location_updated_at: Time.current) # online no mapa
      end

      before do
        me.update!(plan: gold)
        me.update_columns(city: "Salvador", state: "BA", address: "endereço antigo")
        allow(ActionCable.server).to receive(:broadcast)
      end

      it "grava o estado desejado sem passar por validações nem pelo geocode do endereço" do
        expect(Geocoder).not_to receive(:search)
        expect_any_instance_of(User).not_to receive(:geocode)

        post "/users/toggle_visibility", params: { invisible: true }, as: :json
        expect(me.reload.invisible).to be(true)

        # mesmo estado de novo (clique duplo / reenvio): continua oculto, não inverte
        post "/users/toggle_visibility", params: { invisible: true }, as: :json
        expect(me.reload.invisible).to be(true)
        expect(me.address).to eq("endereço antigo")
      end

      it "ficar oculto avisa os mapas na hora (leave)" do
        post "/users/toggle_visibility", params: { invisible: true }, as: :json

        expect(ActionCable.server).to have_received(:broadcast).with("map_updates", { action: "leave", user_id: me.id })
      end

      it "ficar visível grava a posição atual e aparece na hora para quem está perto" do
        me.update_columns(invisible: true)
        neighbor

        post "/users/toggle_visibility", params: { invisible: false, latitude: -12.99052, longitude: -38.45601 }, as: :json

        me.reload
        expect(me.invisible).to be(false)
        expect([ me.latitude, me.longitude ]).to eq([ -12.99052, -38.45601 ])
        expect(me.last_location_updated_at).to be_within(5.seconds).of(Time.current)
        expect(ActionCable.server).to have_received(:broadcast)
          .with(MapChannel.user_stream(neighbor.id), hash_including(action: "update", user_id: me.id))
      end

      it "sem posição no pedido, reaparece na última posição conhecida" do
        me.update_columns(invisible: true)
        neighbor

        post "/users/toggle_visibility", params: { invisible: false }, as: :json

        expect([ me.reload.latitude, me.longitude ]).to eq([ -12.9905, -38.456 ])
        expect(ActionCable.server).to have_received(:broadcast)
          .with(MapChannel.user_stream(neighbor.id), hash_including(action: "update", user_id: me.id))
      end
    end
  end

  it "a página diz ao map_3d.js se a pessoa pode usar o modo oculto (aviso do Gold sem esperar o servidor)" do
    get "/discover_3d"

    expect(Nokogiri::HTML(response.body).at_css("#current-user-data")["data-can-invisible"]).to eq("false")
  end
end
