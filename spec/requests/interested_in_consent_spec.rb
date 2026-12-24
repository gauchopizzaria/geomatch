require "rails_helper"

# Passo 7 das correções LGPD: "Quem quero conhecer" (pode revelar orientação sexual)
# só com autorização, "Prefiro não informar" e "Mostrar no meu perfil" desligado.
RSpec.describe "Quem quero conhecer (interested_in)", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:origin) { [ -14.7876, -39.2781 ] }


  describe "onboarding" do
    let(:user) { create(:user, plan: free_plan, onboarding_completed: false, interested_in: nil) }

    before { sign_in user, scope: :user }

    def submit(extra = {})
      patch "/onboarding", params: { user: { gender: "Mulher", interested_in: "Homem", education_level: "high_school",
                                             birthdate: "1990-01-01", phone: "73999990000", zip_code: "45600000" }.merge(extra) }
    end

    it "mostra a autorização desmarcada e 'Prefiro não informar' (Mostrar no perfil fica para Editar perfil)" do
      get "/onboarding"
      page = Nokogiri::HTML(response.body)

      expect(page.css('input[name="user[interested_in]"]').map { |i| i["value"] }).to include(User::INTERESTED_IN_NOT_INFORMED)
      consent = page.at_css('input[name="user[interested_in_consent]"]')
      expect(consent["checked"]).to be_nil
      expect(consent.parent.text.squish)
        .to eq("Autorizo usar essa resposta para sugerir perfis. Ela pode revelar minha orientação sexual. Posso retirar a autorização quando quiser.")
      expect(page.at_css('input[name="user[show_interested_in]"]')).to be_nil
    end

    it "sem a autorização não salva a escolha" do
      submit

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("marque a autorização")
      expect(user.reload.interested_in).to be_nil
      expect(user.onboarding_completed).to be(false)
    end

    it "com a autorização salva e registra em user_consents; 'Mostrar no meu perfil' fica desligado" do
      submit(interested_in_consent: "1")

      expect(response).to redirect_to(onboarding_map_path)
      user.reload
      expect(user).to have_attributes(interested_in: "Homem", show_interested_in: false)
      expect(user.user_consents.find_by(kind: "interested_in")).to have_attributes(granted: true, source: "complete_onboarding")
    end

    it "'Prefiro não informar' não exige a autorização e não grava o valor" do
      submit(interested_in: User::INTERESTED_IN_NOT_INFORMED)

      expect(response).to redirect_to(onboarding_map_path)
      expect(user.reload.interested_in).to be_nil
      expect(user.user_consents.where(kind: "interested_in")).to be_empty
    end
  end

  describe "o que outros usuários recebem" do
    let(:viewer) { create(:user, onboarding_completed: true, plan: free_plan) }
    let!(:other) { create(:user, onboarding_completed: true, plan: free_plan, interested_in: "Mulher") }

    before do
      [ viewer, other ].each do |person|
        person.update_columns(latitude: origin[0], longitude: origin[1], last_seen_at: Time.current, last_location_updated_at: Time.current)
      end
      sign_in viewer, scope: :user
    end

    def nearby_item
      get "/users/nearby", params: { latitude: origin[0], longitude: origin[1] }, headers: { "Accept" => "application/json" }
      response.parsed_body.find { |u| u["id"] == other.id }
    end

    it "valor já salvo (de antes da autorização) fica escondido por padrão" do
      expect(nearby_item["interested_in"]).to be_nil
    end

    it "só vai para os outros com 'Mostrar no meu perfil' ligado" do
      other.update_columns(show_interested_in: true)

      expect(nearby_item["interested_in"]).to eq("Mulher")
    end
  end

  describe "retirar a autorização em Privacidade e localização" do
    let(:user) { create(:user, onboarding_completed: true, plan: free_plan, interested_in: "Homem", show_interested_in: true) }

    before do
      user.record_consent!("interested_in", granted: true, version: nil)
      sign_in user, scope: :user
    end

    it "apaga o valor e o 'Mostrar no meu perfil'" do
      post "/privacidade/autorizacoes/interested_in", params: { granted: "false" }

      expect(user.reload).to have_attributes(interested_in: nil, show_interested_in: false)
      expect(user.consent_granted?("interested_in")).to be(false)
    end
  end

  describe "Editar perfil" do
    let(:user) { create(:user, onboarding_completed: true, plan: free_plan, interested_in: nil) }

    before { sign_in user, scope: :user }

    it "mudar para um valor exige a autorização" do
      patch "/profile", params: { user: { interested_in: "Mulher" } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(user.reload.interested_in).to be_nil
    end

    it "com a autorização salva e pode ligar 'Mostrar no meu perfil'" do
      patch "/profile", params: { user: { interested_in: "Mulher", interested_in_consent: "1", show_interested_in: "1" } }

      expect(user.reload).to have_attributes(interested_in: "Mulher", show_interested_in: true)
      expect(user.consent_granted?("interested_in")).to be(true)
    end

    it "valor antigo sem autorização não trava a edição de outras coisas" do
      user.update_columns(interested_in: "Homem")

      patch "/profile", params: { user: { interested_in: "Homem", bio: "Oi" } }

      expect(user.reload).to have_attributes(bio: "Oi", interested_in: "Homem", show_interested_in: false)
    end
  end
end
