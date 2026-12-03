require "rails_helper"

RSpec.describe "Logout (Users::SessionsController#destroy)", type: :request do
  let(:me) do
    create(:user, onboarding_completed: true, latitude: -12.9905, longitude: -38.456).tap do |user|
      user.update_columns(apns_token: "token-do-iphone", last_location_updated_at: Time.current)
    end
  end

  before do
    allow(ActionCable.server).to receive(:broadcast)
    sign_in me, scope: :user
  end

  it "apaga o token de push do iPhone — a conta que saiu não recebe mais notificações no aparelho" do
    delete "/users/sign_out", as: :json

    expect(response).to have_http_status(:ok)
    expect(me.reload.apns_token).to be_nil
  end

  it "continua tirando a pessoa do mapa (coordenadas apagadas + leave)" do
    delete "/users/sign_out", as: :json

    me.reload
    expect([ me.latitude, me.longitude, me.last_location_updated_at ]).to all(be_nil)
    expect(ActionCable.server).to have_received(:broadcast).with("map_updates", { action: "leave", user_id: me.id })
  end
end
