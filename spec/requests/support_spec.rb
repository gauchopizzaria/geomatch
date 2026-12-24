require "rails_helper"

# Ajuda e suporte (/suporte) no visual do site novo (site_novo.css, .gm-site.lview).
RSpec.describe "Ajuda e suporte (/suporte)", type: :request do
  let!(:free) { create(:plan, :free) }

  let(:questions) do
    [ "Como excluir minha conta?", "Como cancelar minha assinatura?", "Quando posso sacar meus Mimos?",
      "Como denunciar alguém?", "Não recebo notificações", "Quero uma cópia dos meus dados" ]
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  context "com login (aberta por 'Ajuda e suporte' em Meu Perfil)" do
    let(:user) { create(:user, onboarding_completed: true, plan: free) }

    before { sign_in user, scope: :user }

    it "monta a tela: voltar para Meu Perfil, 190, Central de Segurança, FAQ e e-mail" do
      get "/suporte"
      expect(response).to have_http_status(:ok)
      page = page_html

      expect(page.at_css("a.lback")["href"]).to eq("/meu-perfil")
      expect(page.at_css("h1").text.squish).to eq("Como podemos ajudar?")
      expect(page.at_css(".ltop p").text).to eq("Respondemos em até 48 horas úteis.")
      expect(page.at_css(".sos a")["href"]).to eq("tel:190")

      safety = page.at_css("a.lsafe")
      expect(safety["href"]).to eq("/safety_center")
      expect(safety.text.squish).to start_with("Central de Segurança")

      items = page.css(".faq details")
      expect(items.map { |d| d.at_css("summary").text.squish }).to eq(questions)
      expect(items.map { |d| d.key?("open") }).to eq([ true, false, false, false, false, false ])
      expect(items.first.at_css("strong").text).to eq("Perfil › Configurações › Encerrar conta")
      expect(items.first.at_css("a")["href"]).to eq("/exclusao-de-conta")

      button = page.at_css(".talk a.btn")
      expect(button.text).to eq("Enviar e-mail")
      expect(button["href"]).to eq("mailto:suporte@geomatchbr.com")
    end

    it "a resposta de cancelamento mantém o pedido de reembolso por e-mail" do
      get "/suporte"
      answer = page_html.css(".faq details")[1]

      expect(answer.text.squish).to include("No cartão", "No Pix ou débito", "Para pedir reembolso, escreva para suporte@geomatchbr.com.")
      expect(answer.css("a").map { |a| a["href"] }).to include("mailto:suporte@geomatchbr.com")
    end

    it "o saque dos Mimos usa o mínimo e o prazo configurados" do
      get "/suporte"
      answer = page_html.css(".faq details")[2].at_css("p").text.squish

      expect(answer).to eq("A partir de R$ 300, via Pix, 2 dias após o recebimento. A chave precisa ser do seu próprio CPF.")
    end

    it "o FAQ do schema.org é JSON válido com as mesmas perguntas, sem HTML" do
      get "/suporte"
      script = page_html.css('script[type="application/ld+json"]').find { |s| s.text.include?("FAQPage") }
      json = JSON.parse(script.text)

      expect(json["@type"]).to eq("FAQPage")
      expect(json["mainEntity"].map { |q| q["name"] }).to eq(questions)
      expect(json["mainEntity"].first["acceptedAnswer"]["text"]).to start_with("No app, vá em Perfil › Configurações › Encerrar conta.")
      expect(json.to_s).not_to include("<strong>", "<a ")
    end
  end

  context "sem login (página pública, link do rodapé)" do
    it "abre sem a Central de Segurança (que pede conta), com voltar para o início e um rodapé só" do
      get "/suporte"
      expect(response).to have_http_status(:ok)
      page = page_html

      expect(page.css(".lsafe")).to be_empty
      expect(page.at_css("a.lback")["href"]).to eq("/")
      expect(page.at_css(".talk a.btn")).to be_present
      expect(page.css(".gm-site-footer").size).to eq(1)
    end
  end
end
