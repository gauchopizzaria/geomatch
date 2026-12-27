require "rails_helper"

# "Pacote do site novo", Parte E: cadastro em 3 etapas (Conta, Perfil, Mapa), 18 anos
# conferidos no servidor antes de criar a conta, aceites com origem, "Quero conhecer" com
# autorização à parte, senha de 8, Google pela mesma tela e contas que já existem.
RSpec.describe "Cadastro em 3 etapas (Parte E)", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let!(:free_plan) { create(:plan, :free) }

  around { |example| travel_to(Time.zone.local(2026, 12, 24, 12)) { example.run } }

  def sign_up(overrides = {})
    post "/users", params: { user: {
      username: "Maria Souza", email: "maria@example.com", phone: "(71) 98888-1234", birthdate: "1999-05-20",
      password: "segredo12", terms_of_use: "1", data_policy: "1"
    }.merge(overrides).compact }
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  describe "etapa 1 — Conta: 18 anos no servidor, antes de criar a conta" do
    it "menor de 18: não cria a conta nem grava nenhum dado" do
      expect { sign_up(birthdate: "2008-12-25") }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(page_html.at_css(".cerr").text).to include("menos de 18 anos")
      expect(UserConsent.count).to eq(0)
      expect(User.exists?(email: "maria@example.com")).to be(false)
    end

    it "quem faz 18 anos hoje pode criar a conta" do
      expect { sign_up(birthdate: "2008-12-24") }.to change(User, :count).by(1)
      expect(User.last.birthdate).to eq(Date.new(2008, 12, 24))
    end

    it "sem data de nascimento: não cria a conta" do
      expect { sign_up(birthdate: "") }.not_to change(User, :count)
      expect(page_html.at_css(".cerr").text).to include("Data de nascimento é obrigatória")

      expect { sign_up(birthdate: nil) }.not_to change(User, :count)
    end

    it "data no futuro: não cria a conta" do
      expect { sign_up(birthdate: "2027-01-10") }.not_to change(User, :count)
      expect(page_html.at_css(".cerr").text).to include("não pode ser no futuro")
    end

    it "aceite faltando (Termos ou Política): não cria a conta" do
      expect { sign_up(terms_of_use: "0") }.not_to change(User, :count)
      expect { sign_up(data_policy: nil) }.not_to change(User, :count)
      expect(page_html.at_css(".cerr").text).to include("Política de Uso de Dados deve ser aceita").or include("deve ser aceita")
      expect(UserConsent.count).to eq(0)
    end

    it "e-mail repetido: não cria outra conta e avisa" do
      create(:user, email: "maria@example.com", plan: free_plan)

      expect { sign_up }.not_to change(User, :count)
      expect(page_html.at_css(".cerr").text).to match(/E-?mail.*(em uso|já está)/i)
    end

    it "grava os aceites dos Termos e da Política com a origem site" do
      sign_up
      rows = User.find_by(email: "maria@example.com").user_consents.index_by(&:kind)

      expect(rows.keys).to contain_exactly("terms", "privacy")
      expect(rows.values.map(&:source).uniq).to eq([ "signup_web" ])
      expect(rows["terms"].version).to eq(LegalDocuments::TERMS_VERSION)
    end
  end

  describe "cadastro pelo Google" do
    before do
      OmniAuth.config.test_mode = true
      OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
        provider: "google_oauth2", uid: "g-777", info: { email: "bia@gmail.com", name: "Bia Santos" }
      )
      get "/users/auth/google_oauth2/callback"
    end

    after do
      OmniAuth.config.mock_auth[:google_oauth2] = nil
      OmniAuth.config.test_mode = false
    end

    it "passa pela mesma etapa Conta: nome e e-mail do Google, sem senha, com nascimento e aceites" do
      expect(response).to redirect_to(new_user_registration_url)
      get "/users/sign_up"
      page = page_html

      expect(page.at_css("#user_email")["value"]).to eq("bia@gmail.com")
      expect(page.at_css("#user_email")["readonly"]).to be_present
      expect(page.at_css("#user_username")["value"]).to eq("Bia Santos")
      expect(page.at_css("#user_password")).to be_nil
      expect(page.at_css("#user_birthdate")).to be_present
      expect(page.css("#c1 .ck input[type=checkbox]").size).to eq(2)
    end

    it "menor de 18 pelo Google também não cria a conta" do
      expect { sign_up(email: "bia@gmail.com", username: "Bia Santos", password: nil, birthdate: "2010-01-01") }
        .not_to change(User, :count)
    end

    it "cria a conta ligada ao Google, sem senha, com os aceites de origem Google" do
      expect { sign_up(email: "bia@gmail.com", username: "Bia Santos", password: nil) }.to change(User, :count).by(1)

      user = User.find_by(email: "bia@gmail.com")
      expect(user).to have_attributes(provider: "google_oauth2", uid: "g-777")
      expect(user.user_consents.pluck(:source).uniq).to eq([ "signup_google" ])
      expect(response).to redirect_to(onboarding_path)
    end
  end

  describe "senha" do
    it "quem já tem senha de 6 caracteres continua entrando" do
      old = create(:user, email: "antiga@example.com", plan: free_plan, onboarding_completed: true)
      old.update_column(:encrypted_password, Devise::Encryptor.digest(User, "abc123"))

      post "/users/sign_in", params: { user: { email: "antiga@example.com", password: "abc123" } }
      expect(response).to have_http_status(:see_other).or have_http_status(:found)
      expect(response.location).not_to include("/users/sign_in")
    end
  end

  describe "etapa 2 — Perfil" do
    let(:user) do
      create(:user, plan: free_plan, onboarding_completed: false, interested_in: nil,
                    birthdate: Date.new(1995, 1, 1), phone: "+5571988881234")
    end

    before do
      sign_in user, scope: :user
      allow_any_instance_of(User).to receive(:geocode)
    end

    def submit(extra = {})
      patch "/onboarding", params: { user: { gender: "Mulher", interested_in: User::INTERESTED_IN_NOT_INFORMED,
                                             zip_code: "45600-000", city: "Itabuna", state: "BA" }.merge(extra) }
    end

    it "pede só o básico: sem escolaridade, e sem celular e nascimento quando já vieram da etapa 1" do
      get "/onboarding"
      page = page_html

      expect(page.at_css(".cst li.on").text).to eq("Perfil")
      expect(page.at_css(".cst li.ok").text).to eq("Conta")
      expect(page.css("#c2 legend").map(&:text)).to eq([ "Eu sou", "Quero conhecer" ])
      expect(page.css("input[name='user[interested_in]']").map { |i| i["value"] })
        .to eq([ "Mulher", "Homem", "Todos", User::INTERESTED_IN_NOT_INFORMED ])
      expect(page.at_css("input[name='user[interested_in_consent]']")["checked"]).to be_nil
      expect(page.at_css("[name='user[education_level]']")).to be_nil
      expect(page.at_css("[name='user[phone]']")).to be_nil
      expect(page.at_css("[name='user[birthdate]']")).to be_nil
      expect(page.at_css("#c-cep-h").text).to eq("Usamos para mostrar sua cidade. O endereço não aparece para ninguém.")
      expect(page.at_css("details.cup summary").text).to eq("Tenho um cupom")
      expect(page.at_css("input[name='user[marketing_opt_in]']")["checked"]).to be_nil
    end

    it "'Prefiro não informar' completa a etapa sem autorização, sem escolaridade, e segue para o Mapa" do
      submit

      expect(response).to redirect_to(onboarding_map_path)
      user.reload
      expect(user).to have_attributes(onboarding_completed: true, interested_in: nil, education_level: nil, gender: "Mulher")
      expect(user.user_consents.where(kind: "interested_in")).to be_empty
    end

    it "promoções: grava a escolha (desmarcada = recusa; marcada = autorização)" do
      submit
      expect(user.user_consents.find_by(kind: "marketing").granted).to be(false)

      other = create(:user, plan: free_plan, onboarding_completed: false, birthdate: Date.new(1990, 1, 1), phone: "+5571977776666")
      sign_in other, scope: :user
      submit(marketing_opt_in: "1")
      expect(other.consent_granted?("marketing")).to be(true)
    end

    it "um envio forjado não troca o nascimento nem o celular já informados" do
      submit(birthdate: "2010-01-01", phone: "11 90000-0000")

      expect(user.reload).to have_attributes(birthdate: Date.new(1995, 1, 1), phone: "+5571988881234")
    end

    it "conta antiga sem celular: pede o celular aqui e grava com +55" do
      user.update_columns(phone: nil)
      get "/onboarding"
      expect(page_html.at_css("[name='user[phone]']")).to be_present

      submit
      expect(response.body).to include("Celular é obrigatório")

      submit(phone: "(73) 99999-0000")
      expect(user.reload.phone).to eq("+5573999990000")
    end
  end

  describe "etapa 3 — Mapa" do
    let(:user) { create(:user, plan: free_plan, onboarding_completed: true, share_location: nil) }

    before { sign_in user, scope: :user }

    it "explica o uso da localização antes do pedido do sistema" do
      get "/onboarding/mapa"
      page = page_html

      expect(page.at_css(".cst li.on").text).to eq("Mapa")
      expect(page.at_css("#c3 h2").text).to eq("Quer aparecer no mapa?")
      expect(page.css("#c3 .cok li").map(&:text)).to include("Com o app em segundo plano, você continua no mapa. No Android, isso pede uma autorização à parte.")
      expect(page.css("#c3 button").map(&:text)).to eq([ "Permitir localização", "Agora não" ])
      expect(page.at_css("#c3")["data-onboarding-location-next-value"]).to eq("/lead")
    end

    it "quem não terminou a etapa Perfil volta para ela" do
      user.update_columns(onboarding_completed: false)
      get "/onboarding/mapa"
      expect(response).to redirect_to(onboarding_path)
    end

    it "'Permitir' liga com o app aberto e deixa o segundo plano para ser perguntado depois" do
      post "/privacidade/localizacao/autorizacao", params: { choice: "allow", source: "signup" }, as: :json

      expect(response.parsed_body["location_consent"]).to eq("foreground")
      user.reload
      expect(user.share_location).to be(true)
      expect(user.user_consents.where(kind: "background_location")).to be_empty
      expect(user.background_location_undecided?).to be(true)

      get "/discover_3d"
      expect(page_html.at_css("#current-user-data")["data-background-undecided"]).to eq("true")
    end

    it "'Agora não' deixa fora do mapa" do
      post "/privacidade/localizacao/autorizacao", params: { choice: "none", source: "signup" }, as: :json

      expect(response.parsed_body["location_consent"]).to eq("off")
      expect(user.reload.share_location).to be(false)
    end
  end

  describe "contas que já existem" do
    let(:user) { create(:user, plan: free_plan, onboarding_completed: true, interested_in: "Mulher", interest_consent: false) }

    before { sign_in user, scope: :user }

    it "'Quero conhecer' salvo sem autorização: pede a autorização no próximo acesso" do
      expect(user.interested_in_consent_pending?).to be(true)

      get "/meu-perfil"
      expect(response).to redirect_to(legal_consent_path)

      get "/aceite"
      page = page_html
      expect(page.at_css("#consent-interest")).to be_present
      expect(page.at_css("#consent-terms")).to be_nil # os Termos atuais já foram aceitos (factory)
    end

    it "sem resposta não segue" do
      post "/aceite", params: { consent: { interested_in: "" } }
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("Quero conhecer")
    end

    it "autorizar grava a autorização e mantém a resposta" do
      post "/aceite", params: { consent: { interested_in: "1" } }

      expect(response).to redirect_to(discover_3d_path)
      expect(user.reload.interested_in).to eq("Mulher")
      expect(user.user_consents.find_by(kind: "interested_in")).to have_attributes(granted: true, source: "reaccept")
      expect(user.interested_in_consent_pending?).to be(false)
    end

    it "não autorizar apaga a resposta (vira 'Prefiro não informar') e registra a recusa" do
      post "/aceite", params: { consent: { interested_in: "0" } }

      expect(user.reload.interested_in).to be_nil
      expect(user.user_consents.find_by(kind: "interested_in").granted).to be(false)
      get "/meu-perfil"
      expect(response).to have_http_status(:ok)
    end
  end
end
