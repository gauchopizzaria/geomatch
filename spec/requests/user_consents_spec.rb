require "rails_helper"

# Passo 5 das correções LGPD: prova do aceite (user_consents), caixas do cadastro,
# novo aceite para quem já tem conta, autorizações opcionais e avisos promocionais.
RSpec.describe "Aceites e autorizações (LGPD)", type: :request do
  let!(:free_plan) { create(:plan, :free) }

  def sign_up(overrides = {})
    post "/users", params: { user: {
      username: "João Silva", email: "joao@example.com", phone: "(71) 99999-9999", birthdate: "1995-03-10",
      password: "segredo12", terms_of_use: "1", data_policy: "1"
    }.merge(overrides).compact }, headers: { "User-Agent" => "RSpec-Browser/1.0" }
  end

  describe "cadastro" do
    it "falha quando as caixas obrigatórias não vêm no pedido" do
      expect { sign_up(terms_of_use: nil) }.not_to change(User, :count)
      expect(response).to have_http_status(:unprocessable_entity)

      expect { sign_up(data_policy: nil) }.not_to change(User, :count)
      expect { sign_up(data_policy: "0") }.not_to change(User, :count)
      expect(UserConsent.count).to eq(0)
    end

    it "grava Termos e Política com versão, IP, navegador e origem; promoções ficam para a etapa 2" do
      expect { sign_up }.to change(User, :count).by(1).and change(UserConsent, :count).by(2)

      user = User.find_by(email: "joao@example.com")
      rows = user.user_consents.index_by(&:kind)
      expect(rows["terms"]).to have_attributes(granted: true, version: LegalDocuments::TERMS_VERSION, source: "signup_web",
                                               user_agent: "RSpec-Browser/1.0")
      expect(rows["terms"].ip).to be_present
      expect(rows["privacy"]).to have_attributes(granted: true, version: LegalDocuments::PRIVACY_VERSION)
      expect(rows).not_to have_key("marketing")
      expect(user.accepted_current_legal_terms?).to be(true)
    end

    it "marcar promoções no pedido do cadastro (app antigo) ainda grava a autorização" do
      sign_up(marketing_opt_in: "1")

      expect(User.find_by(email: "joao@example.com").consent_granted?("marketing")).to be(true)
    end

    it "o cadastro pelo app (Turbo Native) grava a origem signup_app" do
      post "/users", params: { user: { username: "Ana Lima", email: "ana@example.com", phone: "(71) 98888-7777",
                                       birthdate: "1990-01-01", password: "segredo12", terms_of_use: "1", data_policy: "1" } },
                     headers: { "User-Agent" => "GeoMatch iOS (Turbo Native)" }

      expect(User.find_by(email: "ana@example.com").user_consents.pluck(:source).uniq).to eq([ "signup_app" ])
    end

    it "se a gravação do aceite falhar, a conta também não é criada (mesma transação)" do
      allow_any_instance_of(User).to receive(:accept_legal_terms!).and_raise(ActiveRecord::RecordInvalid.new(UserConsent.new))

      expect { sign_up rescue nil }.not_to change(User, :count)
    end

    it "cadastro iniciado pelo Google grava a origem signup_google" do
      OmniAuth.config.test_mode = true
      OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
        provider: "google_oauth2", uid: "g-123", info: { email: "google@example.com", name: "Bia Santos" }
      )
      get "/users/auth/google_oauth2/callback"
      expect(response).to redirect_to(new_user_registration_url)

      sign_up(email: "google@example.com", username: "Bia Santos", password: nil)

      user = User.find_by(email: "google@example.com")
      expect(user).to be_present
      expect(user.user_consents.pluck(:source).uniq).to eq([ "signup_google" ])
      expect(user).to have_attributes(provider: "google_oauth2", uid: "g-123")
    ensure
      OmniAuth.config.mock_auth[:google_oauth2] = nil
      OmniAuth.config.test_mode = false
    end

    it "contas criadas por seeds, testes ou admin não exigem as caixas" do
      expect { create(:user, plan: free_plan, legal_consents: false) }.to change(User, :count).by(1)
      expect(UserConsent.count).to eq(0)
    end
  end

  describe "registro só de inclusão" do
    it "não deixa editar nem apagar um aceite" do
      user = create(:user, plan: free_plan, legal_consents: false)
      row = user.record_consent!("marketing", granted: true)

      expect { row.update!(granted: false) }.to raise_error(ActiveRecord::ReadOnlyRecord)
      expect { row.destroy }.to raise_error(ActiveRecord::ReadOnlyRecord)
    end
  end

  describe "novo aceite de quem já tem conta" do
    let(:user) { create(:user, plan: free_plan, onboarding_completed: true, legal_consents: false) }

    before { sign_in user, scope: :user }

    it "manda para /aceite antes de continuar e volta para onde estava depois" do
      get "/meu-perfil"
      expect(response).to redirect_to(legal_consent_path)

      get "/aceite"
      page = Nokogiri::HTML(response.body)
      expect(page.css("input[type=checkbox]").map { |c| c["checked"] }).to all(be_nil)
      expect(page.text).to include("Sair").and include("Encerrar minha conta")

      post "/aceite", params: { consent: { terms_of_use: "1", data_policy: "1" } }
      expect(response).to redirect_to("/meu-perfil")
      expect(user.reload.accepted_current_legal_terms?).to be(true)
      expect(user.user_consents.find_by(kind: "terms").source).to eq("reaccept")

      get "/meu-perfil"
      expect(response).to have_http_status(:ok)
    end

    it "sem as duas caixas não aceita" do
      post "/aceite", params: { consent: { terms_of_use: "1" } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(user.user_consents.count).to eq(0)
    end

    it "quem aceitou versão antiga também vê o novo aceite" do
      user.record_consent!("terms", granted: true, version: "1.0")
      user.record_consent!("privacy", granted: true, version: "1.0")

      get "/meu-perfil"
      expect(response).to redirect_to(legal_consent_path)
    end

    it "não bloqueia Termos, Política, suporte, exclusão de conta nem pedidos JSON" do
      %w[/termos /politica-de-privacidade /suporte /exclusao-de-conta].each do |path|
        get path
        expect(response).to have_http_status(:ok), "#{path} deveria abrir"
      end

      get "/stories", headers: { "Accept" => "application/json" }
      expect(response).to have_http_status(:ok)
    end

    it "sem a tabela (migration não aplicada) ninguém é bloqueado" do
      allow(UserConsent).to receive(:available?).and_return(false)

      get "/meu-perfil"
      expect(response).to have_http_status(:ok)
    end
  end

  describe "autorizações em Privacidade e localização" do
    let(:user) { create(:user, plan: free_plan, onboarding_completed: true) }

    before { sign_in user, scope: :user }

    it "mostra o que foi aceito e permite retirar promoções criando uma nova linha" do
      user.record_consent!("marketing", granted: true, version: nil)

      get "/privacidade"
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#prv-consents")).to be_present
      expect(page.text).to include("Termos de Uso").and include("versão #{LegalDocuments::TERMS_VERSION}")

      expect { post "/privacidade/autorizacoes/marketing", params: { granted: "false" } }
        .to change(UserConsent, :count).by(1)
      expect(user.consent_granted?("marketing")).to be(false)
      expect(user.user_consents.where(kind: "marketing").pluck(:granted)).to contain_exactly(true, false)
    end

    it "Termos e Política não podem ser retirados por aqui" do
      post "/privacidade/autorizacoes/terms", params: { granted: "false" }

      expect(response).to have_http_status(:not_found)
      expect(user.accepted_current_legal_terms?).to be(true)
    end
  end

  describe "avisos (Announcement)" do
    let!(:with_marketing) { create(:user, plan: free_plan, legal_consents: false) }
    let!(:without_marketing) { create(:user, plan: free_plan, legal_consents: false) }
    let!(:withdrew) { create(:user, plan: free_plan, legal_consents: false) }

    before do
      with_marketing.record_consent!("marketing", granted: true, version: nil)
      without_marketing.record_consent!("marketing", granted: false, version: nil)
      withdrew.record_consent!("marketing", granted: true, version: nil)
      UserConsent.create!(user_id: withdrew.id, kind: "marketing", granted: false, created_at: 1.minute.from_now)
    end

    def announcement(category)
      Announcement.create!(title: "Oi", body: "Novidade", category: category, status: "sent", sent_at: Time.current)
    end

    it "promoção só vai para quem autorizou (e não retirou)" do
      ids = announcement("promotional").audience_scope.pluck(:id)

      expect(ids).to include(with_marketing.id)
      expect(ids).not_to include(without_marketing.id, withdrew.id)
    end

    it "aviso de serviço ou segurança vai para todos" do
      ids = announcement("service").audience_scope.pluck(:id)

      expect(ids).to include(with_marketing.id, without_marketing.id, withdrew.id)
    end

    it "a folha Novidade de promoção só aparece para quem autorizou" do
      promo = announcement("promotional")

      expect(Announcement.pending_for(with_marketing.reload)).to eq(promo)
      expect(Announcement.pending_for(without_marketing.reload)).to be_nil
    end

    it "novo aviso nasce como promoção" do
      expect(Announcement.new.category).to eq("promotional")
    end
  end
end
