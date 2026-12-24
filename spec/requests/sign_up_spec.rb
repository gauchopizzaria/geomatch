require "rails_helper"

# Cadastro, etapa 1 de 3 — Conta (/users/sign_up), no visual da prévia do site novo
RSpec.describe "Criar conta", type: :request do
  let!(:free_plan) { create(:plan, :free) }

  def sign_up(overrides = {})
    post "/users", params: { user: {
      username: "João Silva", email: "joao@example.com", phone: "(71) 99999-9999", birthdate: "1995-03-10",
      password: "segredo12", terms_of_use: "1", data_policy: "1"
    }.merge(overrides).compact }
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  it "mostra a etapa Conta: campos, textos, aceites desmarcados e o rodapé único" do
    get "/users/sign_up"
    page = page_html

    expect(page.at_css(".site-header .brand-name").text).to eq("GeoMatch") # cabeçalho do site, com Entrar
    expect(page.css(".cst li").map(&:text)).to eq(%w[Conta Perfil Mapa])
    expect(page.at_css(".cst li.on").text).to eq("Conta")
    expect(page.at_css(".cadt h1").text.squish).to eq("Tem gente legal por perto.")
    expect(page.at_css("#c1 h2").text).to eq("Crie sua conta")

    expect(page.css("#c1 .cf > label").map(&:text)).to eq([ "Nome completo", "Data de nascimento", "E-mail", "Celular", "Senha" ])
    expect(page.at_css("input#user_birthdate")["type"]).to eq("date")
    expect(page.at_css("#c-nasc-h").text).to eq("O GeoMatch é só para maiores de 18 anos.")
    expect(page.at_css("#c-cel-h").text).to eq("Para proteger sua conta e receber Mimos enviados ao seu número.")
    expect(page.at_css("#c-sen-h").text.squish).to eq("Mínimo de 8 caracteres")
    expect(page.at_css("input#user_password")["minlength"]).to eq("8")
    expect(page.at_css("input[name='user[password_confirmation]']")).to be_nil # sem "Confirmar senha"
    expect(page.at_css("input[name='user[education_level]']")).to be_nil

    checks = page.css("#c1 .ck")
    expect(checks.map { |c| c.text.squish }).to eq([ "Li e aceito os Termos de Uso.", "Li a Política de Privacidade." ])
    expect(checks.css("a").map { |a| a["href"] }).to eq([ "/termos", "/politica-de-privacidade" ])
    expect(checks.css("input[type=checkbox]").map { |c| c["checked"] }).to all(be_nil)
    expect(page.at_css("input[name='user[marketing_opt_in]']")).to be_nil # promoções ficam na etapa 2

    expect(page.at_css("#c1 button[type=submit]").text).to eq("Continuar")
    expect(page.at_css("#c1 .cl a")["href"]).to eq("/users/sign_in")
    expect(page.css(".gm-site-footer").size).to eq(1)
    expect(response.body).not_to include("GeoMatch Inc", "Usado só para segurança")
  end

  it "cria a conta com o celular +55, sem confirmar a senha, e segue para a etapa Perfil" do
    expect { sign_up }.to change(User, :count).by(1)

    expect(response).to redirect_to(onboarding_path)
    user = User.find_by(email: "joao@example.com")
    expect(user).to have_attributes(username: "João Silva", phone: "+5571999999999", birthdate: Date.new(1995, 3, 10))
  end

  it "erros aparecem no cartão e os termos são obrigatórios" do
    expect { sign_up(terms_of_use: "0") }.not_to change(User, :count)

    expect(response).to have_http_status(:unprocessable_entity)
    page = page_html
    expect(page.at_css("#c1 .cerr").text).to include("Os Termos de Uso devem ser aceitos")
    expect(page.at_css("#user_phone")["value"]).to eq("(71) 99999-9999") # sem o +55, que fica fixo ao lado
  end

  it "senha com menos de 8 caracteres não cria a conta" do
    expect { sign_up(password: "abc1234") }.not_to change(User, :count)
    expect(page_html.at_css(".cerr").text).to include("8 caracteres")
  end

  it "as outras páginas sem login continuam com o cabeçalho de sempre" do
    get "/termos"
    page = page_html

    expect(page.at_css(".site-header")).to be_present
    expect(page.at_css(".au-header")).to be_nil
  end
end
