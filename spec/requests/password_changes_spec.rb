require "rails_helper"

# Mudar senha (/meu-perfil/senha) — PasswordChangesController
RSpec.describe "Mudar senha", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan, password: "senhaAntiga1") }

  def change_password(current:, password:, confirmation: password)
    patch "/meu-perfil/senha",
          params: { user: { current_password: current, password: password, password_confirmation: confirmation } }
  end

  def errors_text
    Nokogiri::HTML(response.body).css(".pw-errors p").map(&:text)
  end

  it "exige login" do
    get "/meu-perfil/senha"
    expect(response).to redirect_to(new_user_session_path)

    patch "/meu-perfil/senha", params: { user: { current_password: "x", password: "y" } }
    expect(response).to redirect_to(new_user_session_path)
  end

  context "logado" do
    before { sign_in user, scope: :user }

    it "Meu Perfil tem a linha Mudar senha apontando para a tela" do
      get "/meu-perfil"
      link = Nokogiri::HTML(response.body).css("a.me-row").find { |a| a.text.squish.include?("Mudar senha") }

      expect(link).to be_present
      expect(link["href"]).to eq("/meu-perfil/senha")
    end

    it "mostra o formulário com os três campos e o link por e-mail" do
      get "/meu-perfil/senha"
      page = Nokogiri::HTML(response.body)

      expect(response).to have_http_status(:ok)
      expect(page.at_css(".wl-appbar h1, .wl-appbar .wl-title")&.text.to_s.squish).to include("Mudar senha")
      expect(page.css(".pw-label").map(&:text)).to eq([ "Senha atual", "Nova senha", "Repita a nova senha" ])
      expect(page.css("input.pw-input").map { |i| i["type"] }).to all(eq("password"))
      expect(page.at_css("#pw-current_password")["autocomplete"]).to eq("current-password")
      expect(page.at_css("#pw-password")["autocomplete"]).to eq("new-password")
      expect(page.at_css(".pw-submit").text).to eq("Salvar nova senha")
      expect(page.at_css(".pw-forgot p").text).to eq("Esqueceu a senha atual?")
      expect(page.at_css("form[action='/meu-perfil/senha/link'] .pw-link-btn")).to be_present
      expect(page.at_css(".pw-note")).to be_nil
    end

    it "quem entra com Google vê o aviso para criar senha por e-mail" do
      user.update_columns(provider: "google_oauth2", uid: "123")
      get "/meu-perfil/senha"
      page = Nokogiri::HTML(response.body)

      expect(page.at_css(".pw-note").text.squish).to include("Você entra com o Google")
      expect(page.at_css(".pw-forgot p").text).to eq("Nunca criou uma senha?")
    end

    it "troca a senha, continua logado e volta para Meu Perfil" do
      change_password(current: "senhaAntiga1", password: "senhaNova22")

      expect(response).to redirect_to(my_profile_path)
      expect(flash[:notice]).to eq("Senha alterada. Use a nova senha no próximo login.")
      expect(user.reload.valid_password?("senhaNova22")).to be(true)
      expect(user.valid_password?("senhaAntiga1")).to be(false)

      get "/meu-perfil"
      expect(response).to have_http_status(:ok)
    end

    it "senha atual errada não troca" do
      change_password(current: "errada", password: "senhaNova22")

      expect(response).to have_http_status(:unprocessable_content)
      expect(errors_text).to eq([ "Senha atual incorreta." ])
      expect(Nokogiri::HTML(response.body).at_css(".pw-field.has-error #pw-current_password")).to be_present
      expect(user.reload.valid_password?("senhaAntiga1")).to be(true)
    end

    it "confirmação diferente não troca" do
      change_password(current: "senhaAntiga1", password: "senhaNova22", confirmation: "outraCoisa")

      expect(response).to have_http_status(:unprocessable_content)
      expect(errors_text).to eq([ "As duas senhas novas não são iguais." ])
      expect(user.reload.valid_password?("senhaAntiga1")).to be(true)
    end

    it "nova senha curta, vazia ou igual à atual não troca" do
      change_password(current: "senhaAntiga1", password: "123")
      expect(errors_text).to eq([ "A nova senha precisa ter pelo menos 6 caracteres." ])

      change_password(current: "senhaAntiga1", password: "")
      expect(errors_text).to eq([ "Informe a nova senha." ])

      change_password(current: "senhaAntiga1", password: "senhaAntiga1")
      expect(errors_text).to eq([ "A nova senha precisa ser diferente da atual." ])

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.valid_password?("senhaAntiga1")).to be(true)
    end

    it "não devolve as senhas digitadas no HTML" do
      change_password(current: "errada", password: "senhaNova22")

      expect(response.body).not_to include("senhaNova22")
      expect(response.body).not_to include('value="errada"')
    end

    it "Receber link por e-mail manda o e-mail de redefinição" do
      expect {
        post "/meu-perfil/senha/link"
      }.to change { ActionMailer::Base.deliveries.size }.by(1)

      expect(ActionMailer::Base.deliveries.last.to).to eq([ user.email ])
      expect(response).to redirect_to(change_password_path)
      expect(flash[:notice]).to eq("Enviamos um link para #{user.email.first(2)}•••@example.com. Ele vale por 6 horas.")
    end
  end
end
