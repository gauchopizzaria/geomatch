require "rails_helper"

# Idade mínima no onboarding mesmo burlando o formulário (o max do campo é só no HTML)
RSpec.describe "Onboarding: idade mínima", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, plan: free_plan, onboarding_completed: false) }

  around { |example| travel_to(Time.zone.local(2026, 12, 24, 12)) { example.run } }
  before { sign_in user, scope: :user }

  def submit(birthdate)
    patch "/onboarding", params: { user: { gender: "female", interested_in: "male", interested_in_consent: "1", education_level: "high_school",
                                           birthdate: birthdate, phone: "73999990000", zip_code: "45600000" } }
  end

  it "recusa menor de 18 enviado direto, sem o campo do formulário" do
    submit("2008-12-25")

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to include("menos de 18 anos")
    expect(user.reload.onboarding_completed).to be(false)
    expect(user.birthdate).to be_nil
  end

  it "recusa data vazia" do
    submit("")
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to include("Data de nascimento é obrigatória")
  end

  it "aceita quem faz 18 anos hoje" do
    allow_any_instance_of(User).to receive(:geocode)
    submit("2008-12-24")

    expect(response).to redirect_to(onboarding_map_path)
    expect(user.reload.birthdate).to eq(Date.new(2008, 12, 24))
  end
end

RSpec.describe "Editar conta: data de nascimento travada", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, plan: free_plan, onboarding_completed: true, birthdate: Date.new(1990, 1, 1), password: "senha123") }

  it "o campo vem desabilitado e um envio forjado não troca a data" do
    sign_in user, scope: :user
    get "/users/edit"
    expect(Nokogiri::HTML(response.body).at_css("input[name='user[birthdate]']")["disabled"]).to be_present

    put "/users", params: { user: { birthdate: "1985-01-01", current_password: "senha123" } }
    expect(user.reload.birthdate).to eq(Date.new(1990, 1, 1))
  end
end
