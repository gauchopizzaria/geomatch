require "rails_helper"

# POST /api/atualizar_localizacao (Api::LocationsController) — serviço de segundo plano do Android
RSpec.describe "Atualizar localização pelo app Android", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:alice) { create(:user, onboarding_completed: true, plan: free_plan, latitude: -14.78, longitude: -39.28) }
  let(:bob)   { create(:user, onboarding_completed: true, plan: free_plan, latitude: -14.79, longitude: -39.27) }

  def token_for(user, exp: 7.days.from_now)
    JwtService.encode(sub: user.id, exp: exp.to_i)
  end

  def send_location(params, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    post "/api/atualizar_localizacao", params: params, headers: headers, as: :json
  end

  it "sem token responde 401 e não muda nada" do
    send_location({ user_id: bob.id, latitude: -12.97, longitude: -38.5 })

    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body["message"]).to eq("Não autorizado")
    expect(bob.reload.latitude).to eq(-14.79)
  end

  it "token inválido ou expirado responde 401" do
    send_location({ latitude: -12.97, longitude: -38.5 }, token: "lixo")
    expect(response).to have_http_status(:unauthorized)

    send_location({ latitude: -12.97, longitude: -38.5 }, token: token_for(alice, exp: 1.minute.ago))
    expect(response).to have_http_status(:unauthorized)
    expect(alice.reload.latitude).to eq(-14.78)
  end

  it "não revela se a conta existe: usuário apagado dá a mesma resposta" do
    token = token_for(alice)
    alice.destroy
    send_location({ latitude: -12.97, longitude: -38.5 }, token: token)

    expect(response).to have_http_status(:unauthorized)
    expect(response.parsed_body["message"]).to eq("Não autorizado")
  end

  it "conta banida é recusada" do
    alice.update_column(:banned_at, Time.current)
    send_location({ latitude: -12.97, longitude: -38.5 }, token: token_for(alice))

    expect(response).to have_http_status(:unauthorized)
    expect(alice.reload.latitude).to eq(-14.78)
  end

  it "token de A com user_id de B muda só A" do
    send_location({ user_id: bob.id, latitude: -12.97, longitude: -38.5 }, token: token_for(alice))

    expect(response).to have_http_status(:ok)
    expect(alice.reload.latitude).to eq(-12.97)
    expect(alice.longitude).to eq(-38.5)
    expect(bob.reload.latitude).to eq(-14.79)
  end

  it "caso normal grava a posição" do
    send_location({ user_id: alice.id, latitude: "-12.9714", longitude: "-38.5014" }, token: token_for(alice))

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["status"]).to eq("sucesso")
    expect(alice.reload.latitude).to be_within(0.0001).of(-12.9714)
  end

  it "parado no mesmo lugar: a hora é renovada e a pessoa continua no mapa" do
    alice.update_columns(share_location: true, last_location_updated_at: 20.minutes.ago)
    expect(User.online_on_map).not_to include(alice)

    send_location({ latitude: -14.78, longitude: -39.28 }, token: token_for(alice))

    expect(response).to have_http_status(:ok)
    expect(User.online_on_map).to include(alice)
  end

  it "avisa em tempo real quem está perto" do
    alice.update_columns(share_location: true)
    bob.update_columns(share_location: true, latitude: -14.7801, longitude: -39.2801, last_location_updated_at: Time.current)

    expect { send_location({ latitude: -14.78, longitude: -39.28 }, token: token_for(alice)) }
      .to have_broadcasted_to(MapChannel.user_stream(bob.id)).with(hash_including(action: "update", user_id: alice.id))
  end

  it "recusa coordenadas fora da faixa, 0,0 ou não numéricas" do
    token = token_for(alice)
    [ { latitude: 91, longitude: 0.5 }, { latitude: 10, longitude: -181 }, { latitude: 0, longitude: 0 },
      { latitude: "abc", longitude: "-38" }, { latitude: nil, longitude: nil } ].each do |coords|
      send_location(coords, token: token)
      expect(response).to have_http_status(:unprocessable_entity), "esperava 422 para #{coords.inspect}"
    end
    expect(alice.reload.latitude).to eq(-14.78)
  end

  it "quem desligou a localização não tem a posição gravada" do
    allow_any_instance_of(User).to receive(:hidden_from_map?).and_return(true)
    send_location({ latitude: -12.97, longitude: -38.5 }, token: token_for(alice))

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["message"]).to eq("Localização não compartilhada")
    expect(alice.reload.latitude).to eq(-14.78)
  end

  it "limita requisições por usuário (429) sem atrapalhar o envio normal" do
    # O contador do rate_limit fica no cache (null_store nos testes): simula a contagem
    store = Api::LocationsController.cache_store
    token = token_for(alice)

    allow(store).to receive(:increment).and_return(Api::LocationsController::RATE_PER_USER)
    send_location({ latitude: -12.97, longitude: -38.5 }, token: token)
    expect(response).to have_http_status(:ok)

    allow(store).to receive(:increment).and_return(Api::LocationsController::RATE_PER_USER + 1)
    send_location({ latitude: -12.96, longitude: -38.5 }, token: token)
    expect(response).to have_http_status(:too_many_requests)
    expect(alice.reload.latitude).to eq(-12.97)
  end
end
