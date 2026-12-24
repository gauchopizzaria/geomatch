require "rails_helper"

# Passo 4 das correções LGPD: sem lista pública de perfis e só o primeiro nome
# para quem ainda não conversa com a pessoa (mapa, stories, cards).
RSpec.describe "Nomes expostos a outros usuários", type: :request do
  let!(:free_plan) { create(:plan, :free) }

  describe "GET /profiles" do
    it "redireciona para a página inicial sem login e não mostra nomes" do
      create(:user, username: "Carlos Eduardo Lima", plan: free_plan)

      get "/profiles"

      expect(response).to have_http_status(:moved_permanently)
      expect(response).to redirect_to("/")
      expect(response.body).not_to include("Carlos")
    end
  end

  describe "User#first_name" do
    it "devolve só a primeira palavra do nome" do
      expect(build(:user, username: "  Ana Paula Souza ").first_name).to eq("Ana")
    end

    it "sem nome usa 'Usuário' e nunca o e-mail" do
      user = build(:user, username: nil, email: "segredo.pessoal@example.com")
      expect(user.first_name).to eq("Usuário")
    end
  end

  describe "mapa (GET /users/nearby)" do
    let(:me) do
      create(:user, onboarding_completed: true, plan: free_plan, username: "Ana Paula Souza",
             latitude: -14.7855, longitude: -39.2806, last_location_updated_at: Time.current)
    end
    let!(:other) do
      create(:user, onboarding_completed: true, plan: free_plan, username: "Carlos Eduardo Lima",
             latitude: -14.7857, longitude: -39.2808, last_location_updated_at: Time.current)
    end

    it "manda só o primeiro nome de quem aparece no mapa" do
      sign_in me, scope: :user
      get "/users/nearby", params: { latitude: -14.7855, longitude: -39.2806 }, headers: { "Accept" => "application/json" }

      expect(response).to have_http_status(:ok)
      item = response.parsed_body.find { |u| u["id"] == other.id }
      expect(item).to be_present
      expect(item["username"]).to eq("Carlos")
      expect(response.body).not_to include("Lima")
    end
  end
end
