require "rails_helper"

# Passo 6 das correções LGPD: autorização de localização antes do rastreio, segundo
# plano só com autorização registrada, apagar a posição ao desligar, logout por aparelho
# e sem posição inventada no /lead.
RSpec.describe "Autorização de localização", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:origin) { [ -14.7876, -39.2781 ] }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan, share_location: nil) }

  def place(person)
    person.update_columns(latitude: origin[0], longitude: origin[1], last_seen_at: Time.current,
                          last_location_updated_at: Time.current)
    person
  end

  before { sign_in user, scope: :user }

  describe "quem ainda não respondeu (share_location nil)" do
    it "não conta como compartilhando: fica fora do mapa e o estado é 'undecided'" do
      place(user)
      viewer = place(create(:user, onboarding_completed: true, plan: free_plan))

      expect(user.location_consent_state).to eq("undecided")
      expect(User.sharing_location).not_to include(user)

      sign_in viewer, scope: :user
      get "/users/nearby", params: { latitude: origin[0], longitude: origin[1] }, headers: { "Accept" => "application/json" }
      expect(response.parsed_body.map { |u| u["id"] }).not_to include(user.id)
    end

    it "o mapa traz a folha de autorização e o estado para o JavaScript" do
      get "/discover_3d"

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#current-user-data")["data-location-consent"]).to eq("undecided")
      expect(page.at_css("#location-consent-sheet")).to be_present
      expect(page.css("#location-consent-sheet [data-location-choice]").map(&:text))
        .to eq([ "Permitir durante o uso do app", "Permitir sempre", "Não permitir" ])
      expect(page.at_css("#location-consent-sheet .lc-text").text.squish).to eq(
        "A GeoMatch coleta sua localização para mostrar você no mapa a quem está a até 300 m, " \
        "mesmo quando o app não está em uso. Os outros veem um ponto aproximado."
      )
    end
  end

  describe "POST /privacidade/localizacao/autorizacao" do
    def choose(choice)
      post "/privacidade/localizacao/autorizacao", params: { choice: choice }, as: :json
      response.parsed_body["location_consent"]
    end

    it "Autorizar em segundo plano: liga e registra a autorização" do
      expect(choose("background")).to eq("background")

      expect(user.reload.share_location).to be(true)
      row = user.user_consents.find_by(kind: "background_location")
      expect(row).to have_attributes(granted: true, source: "map_prompt")
    end

    it "Permitir durante o uso e Permitir sempre: as duas seguem em segundo plano" do
      %w[in_use always].each do |choice|
        expect(choose(choice)).to eq("background")
        expect(user.user_consents.where(source: "map_prompt_#{choice}", granted: true)).to exist
      end
    end

    it "Só com o app aberto: liga sem segundo plano e registra a recusa" do
      expect(choose("foreground")).to eq("foreground")

      expect(user.reload.share_location).to be(true)
      expect(user.consent_granted?("background_location")).to be(false)
      expect(user.user_consents.where(kind: "background_location").pluck(:granted)).to eq([ false ])
    end

    it "Agora não: desliga, apaga a posição e retira o segundo plano" do
      place(user)
      user.record_consent!("background_location", granted: true, version: nil)

      expect { choose("none") }.to have_broadcasted_to("map_updates").with(action: "leave", user_id: user.id)

      expect(user.reload).to have_attributes(share_location: false, latitude: nil, longitude: nil)
      expect(user.location_consent_state).to eq("off")
      expect(user.consent_granted?("background_location")).to be(false)
    end

    it "seta desligada (off): some e apaga a posição; ao religar volta o segundo plano" do
      place(user)
      user.set_share_location!(true)
      user.record_consent!("background_location", granted: true, version: nil)

      expect { choose("off") }.to have_broadcasted_to("map_updates").with(action: "leave", user_id: user.id)
      expect(user.reload).to have_attributes(share_location: false, latitude: nil, longitude: nil)
      expect(choose("allow")).to eq("background")
    end

    it "sem a tabela user_consents, segundo plano vale como 'só com o app aberto'" do
      allow(UserConsent).to receive(:available?).and_return(false)

      expect(choose("background")).to eq("foreground")
      expect(user.reload.share_location).to be(true)
    end

    it "escolha inválida não muda nada" do
      post "/privacidade/localizacao/autorizacao", params: { choice: "x" }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(user.reload.share_location).to be_nil
    end
  end

  it "retirada automática antiga (location_off) não conta como recusa; a da pessoa conta" do
    user.update_columns(share_location: true)
    user.record_consent!("background_location", granted: false, version: nil, context: { source: "location_off" })
    expect(User.find(user.id).background_location_undecided?).to be(true)

    user.record_consent!("background_location", granted: false, version: nil, context: { source: "privacy_settings" })
    expect(User.find(user.id).background_location_undecided?).to be(false)
  end

  it "desligar e religar em Privacidade mantém o segundo plano autorizado" do
    user.update_columns(share_location: true)
    user.record_consent!("background_location", granted: true, version: nil)

    post "/privacidade/localizacao", as: :json
    expect(response.parsed_body["location_consent"]).to eq("off")
    post "/privacidade/localizacao", as: :json
    expect(response.parsed_body["location_consent"]).to eq("background")
  end

  describe "desligar por qualquer caminho apaga a posição" do
    it "ao salvar share_location false, latitude, longitude e last_location_updated_at somem" do
      place(user)
      user.set_share_location!(false)

      expect(user.reload).to have_attributes(latitude: nil, longitude: nil, last_location_updated_at: nil)
    end
  end

  describe "logout (DELETE /users/sign_out)" do
    before do
      user.update_columns(apns_token: "ios-token", fcm_token: "android-token")
      user.push_subscriptions.create!(endpoint: "https://push.example/abc", p256dh: "k", auth: "a")
      user.push_subscriptions.create!(endpoint: "https://push.example/outro", p256dh: "k", auth: "a")
    end

    it "saindo do Android remove só o token do Android" do
      delete "/users/sign_out", params: { platform: "android" }, as: :json

      expect(user.reload).to have_attributes(fcm_token: nil, apns_token: "ios-token")
    end

    it "saindo do iPhone remove só o token do iPhone" do
      delete "/users/sign_out", params: { platform: "ios" }, as: :json

      expect(user.reload).to have_attributes(apns_token: nil, fcm_token: "android-token")
    end

    it "saindo do navegador remove só a inscrição Web Push dele" do
      delete "/users/sign_out", params: { platform: "web", endpoint: "https://push.example/abc" }, as: :json

      expect(user.reload).to have_attributes(apns_token: "ios-token", fcm_token: "android-token")
      expect(user.push_subscriptions.pluck(:endpoint)).to eq([ "https://push.example/outro" ])
    end

    it "pedido de página (botão do cabeçalho) volta para o início" do
      delete "/users/sign_out"

      expect(response).to redirect_to(root_path)
    end
  end

  describe "/lead sem posição" do
    it "fora do desenvolvimento não grava posição inventada e pede para ativar a localização" do
      user.update_columns(share_location: true, latitude: nil, longitude: nil)

      get "/lead"

      expect(response).to have_http_status(:ok)
      expect(user.reload.latitude).to be_nil
      expect(Nokogiri::HTML(response.body).at_css(".le-title").text).to eq("Ative sua localização")
    end
  end
end
