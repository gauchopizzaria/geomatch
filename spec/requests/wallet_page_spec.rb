require "rails_helper"

# Tela /carteira ("Minha Carteira" em Meu Perfil) — pages/mimo_wallet.html.erb.
# O saldo e o extrato também são atualizados pelo wallet_controller.js (JSON de /wallet).
RSpec.describe "Carteira (/carteira)", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan) }

  before { sign_in user, scope: :user }

  def open_wallet
    get "/carteira"
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body)
  end

  it "mostra o mockup: título, card com o saldo disponível, ações, filtros e rodapé" do
    user.create_wallet!(balance_cents: 4_200, pending_withdrawal_cents: 1_000)
    page = open_wallet

    expect(page.at_css(".wl-title").text).to eq("Carteira")
    expect(page.at_css("a.wl-back")["href"]).to eq("/meu-perfil")

    card = page.at_css(".wl-card")
    expect(card["data-controller"]).to eq("balance-visibility")
    expect(card["class"]).not_to include("is-balance-hidden")
    expect(card.at_css(".wl-card-label").text).to eq("Saldo disponível")
    expect(card.at_css(".wl-amount-currency").text).to eq("R$")
    expect(card.at_css('.wl-amount-value[data-wallet-target="balance"]').text).to eq("32,00") # 42 - 10 reservados
    expect(card.at_css(".wl-reserved").text.squish).to eq("R$ 10,00 reservado em saque solicitado")
    expect(card.at_css("a.wl-btn--add")["href"]).to eq("/mimos/depositar")
    expect(card.at_css("a.wl-btn--add").text.squish).to eq("Adicionar")
    expect(card.at_css("button.wl-btn--pix")["data-action"]).to eq("wallet#goToWithdraw")
    expect(card.at_css("button.wl-btn--pix").text.squish).to eq("Sacar via Pix")

    expect(page.at_css(".wl-history-title").text).to eq("Histórico")
    filters = page.css('.wl-filter[data-wallet-target="filter"]')
    expect(filters.map { |f| [ f.text, f["data-filter"], f["aria-pressed"] ] })
      .to eq([ %w[Tudo all true], %w[Entradas in false], %w[Saídas out false] ])
    expect(page.at_css('[data-wallet-target="history"]')).to be_present
    expect(page.at_css(".wl-secure").text.squish).to eq("Pagamentos e saques protegidos com criptografia")
    expect(page.at_css(".sidebar")).to be_nil
  end

  it "sem carteira ainda: R$ 0,00 e nada reservado" do
    page = open_wallet

    expect(page.at_css(".wl-amount-value").text).to eq("0,00")
    expect(page.at_css(".wl-reserved")["class"]).not_to include("is-visible")
  end

  it "saldo escondido em Meu Perfil continua escondido aqui (mesmo cookie)" do
    cookies[:hide_wallet_balance] = "1"
    page = open_wallet

    expect(page.at_css(".wl-card")["class"]).to include("is-balance-hidden")
    expect(page.at_css(".wl-eye")["aria-label"]).to eq("Mostrar saldo")
  end

  describe "aviso 'Saque a caminho!' depois de pedir o saque" do
    def request_withdrawal(owner, amount_cents: 30_000)
      owner.wallet || owner.create_wallet!(balance_cents: 50_000)
      owner.withdrawal_requests.create!(amount_cents: amount_cents, pix_key: "52998224725", pix_key_type: "cpf")
    end

    it "mostra o valor e as etapas" do
      wr = request_withdrawal(user)

      get "/carteira", params: { saque: "solicitado", id: wr.id }
      page = Nokogiri::HTML(response.body)

      notice = page.at_css(".ws-overlay")
      expect(notice["data-controller"]).to eq("withdraw-success")
      expect(notice.at_css(".ws-title").text).to eq("Saque a caminho!")
      expect(notice.at_css(".ws-amount").text.squish).to eq("R$ 300,00")
      expect(notice.at_css(".ws-text").text).to eq("Vamos avisar quando o dinheiro cair na sua conta.")
      expect(notice.css(".ws-step").map { |s| s.text.squish })
        .to eq([ "Solicitado agora", "Processando em andamento", "Na sua conta até 1 dia útil" ])
    end

    it "não aparece sem o parâmetro, para saque antigo nem para saque de outra pessoa" do
      expect(open_wallet.at_css(".ws-overlay")).to be_nil

      old = request_withdrawal(user)
      old.update_columns(created_at: 1.hour.ago)
      get "/carteira", params: { saque: "solicitado", id: old.id }
      expect(Nokogiri::HTML(response.body).at_css(".ws-overlay")).to be_nil

      other = create(:user, onboarding_completed: true, plan: free_plan)
      theirs = request_withdrawal(other)
      get "/carteira", params: { saque: "solicitado", id: theirs.id }
      expect(Nokogiri::HTML(response.body).at_css(".ws-overlay")).to be_nil
    end
  end
end

RSpec.describe "Adicionar saldo (/mimos/depositar)", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan) }

  before { sign_in user, scope: :user }

  it "mostra o mockup: R$ 50 escolhido, saldo depois e o botão com o valor" do
    user.create_wallet!(balance_cents: 2_000)
    get "/mimos/depositar"
    page = Nokogiri::HTML(response.body)
    root = page.at_css('[data-controller="wallet"]')

    expect(root["data-wallet-mode-value"]).to eq("deposit")
    expect(root["data-wallet-available-value"]).to eq("2000")
    expect(root["data-wallet-minimum-value"]).to eq(WalletDepositService::MINIMUM_DEPOSIT_CENTS.to_s)
    expect(page.at_css(".wl-title").text).to eq("Adicionar saldo")
    expect(page.at_css(".wl-subtitle").text).to eq("Coloque saldo na sua carteira e use quando quiser.")
    expect(page.at_css("a.wl-back")["href"]).to eq("/carteira")
    expect(page.at_css(".wl-amount-card-label").text).to eq("Valor a adicionar")
    expect(page.at_css("#wl-amount")["value"]).to eq("50,00")
    expect(page.at_css(".wl-after").text.squish).to eq("Saldo depois: R$ 70,00")
    expect(page.css(".wl-preset").map { |b| b.text.squish }).to eq([ "R$ 20", "R$ 50", "R$ 100", "Outro" ])
    expect(page.at_css(".wl-preset.is-active").text).to eq("R$ 50")
    expect(page.at_css(".wl-note").text.squish).to eq("O saldo fica guardado na sua carteira, e você pode sacar via Pix quando quiser.")
    expect(page.at_css(".wl-submit").text.squish).to eq("Adicionar R$ 50,00")
    expect(page.at_css(".wl-footer-note")).to be_nil
    expect(response.body).not_to include("Mercado Pago")
  end
end

RSpec.describe "Sacar via Pix (/carteira/sacar)", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan) }

  before { sign_in user, scope: :user }

  it "começa no que dá para sacar, com os 4 tipos de chave, o titular e as regras do saque" do
    user.create_wallet!(balance_cents: 30_000, pending_withdrawal_cents: 5_000,
                        pix_key: "+5571987654321", pix_key_type: "phone",
                        payout_holder_name: "Samuel Santiago", payout_holder_cpf: "52998224725")
    get "/carteira/sacar"
    page = Nokogiri::HTML(response.body)
    root = page.at_css('[data-controller="wallet"]')

    expect(root["data-wallet-mode-value"]).to eq("withdraw")
    expect(root["data-wallet-available-value"]).to eq("25000")
    expect(root["data-wallet-key-type-value"]).to eq("phone")
    expect(root["data-wallet-identity-value"]).to eq("locked")
    expect(root["data-wallet-password-required-value"]).to eq("true")
    expect(page.at_css(".wl-title").text).to eq("Sacar via Pix")
    expect(page.at_css(".wl-subtitle").text).to eq("O dinheiro vai direto para a sua conta.")
    expect(page.at_css(".wl-amount-card-label").text).to eq("Quanto você quer sacar?")
    expect(page.at_css("#wl-amount")["value"]).to eq("250,00")
    expect(page.at_css(".wl-available").text.squish).to eq("Disponível R$ 250,00 Sacar tudo")
    expect(page.at_css(".wl-on-hold")).to be_nil
    expect(page.css(".wl-keytile").map { |b| [ b.text.squish, b["data-key-type"] ] })
      .to eq([ %w[CPF cpf], %w[Celular phone], %w[E-mail email], %w[Aleatória random] ])
    expect(page.at_css(".wl-keytile.is-active").text.squish).to eq("Celular")
    expect(page.at_css("label[for=wl-key]").text.squish).to eq("Chave Pix (celular)")
    expect(page.at_css("#wl-key")["value"]).to eq("(71) 98765-4321")
    expect(page.at_css(".wl-holder").text.squish).to eq("SS Samuel Santiago CPF •••.982.247-•• É você")
    expect(page.at_css(".wl-holder-form")).to be_nil
    expect(page.at_css(".wl-note--shield").text.squish).to start_with("A chave precisa ser sua Use qualquer chave Pix")
    expect(page.at_css(".wl-meta").text.squish).to eq("Saque mínimo de R$ 300,00 · cai em até 1 dia útil")
    expect(page.at_css(".wl-submit").text.squish).to eq("Sacar R$ 250,00")
    expect(page.at_css(".wl-footer-note").text).to eq("Confira a chave e o nome antes de confirmar.")
    expect(page.at_css("[data-wallet-target=confirmSheet] h2").text).to eq("Confirmar saque")
    expect(page.at_css(".wl-slide").text.squish).to include("Deslize para confirmar")
    expect(page.at_css("[data-wallet-target=passwordSheet] h2").text).to eq("Digite sua senha")
    expect(page.at_css(".wl-forgot")["href"]).to eq("/users/password/new")
  end

  it "1º saque: pede nome completo e CPF (o mesmo nome do perfil)" do
    user.update!(username: "Samuel Santiago")
    user.create_wallet!(balance_cents: 30_000)
    get "/carteira/sacar"
    page = Nokogiri::HTML(response.body)

    expect(page.at_css('[data-controller="wallet"]')["data-wallet-identity-value"]).to eq("new")
    expect(page.at_css(".wl-holder")).to be_nil
    expect(page.at_css(".wl-holder-form").text.squish).to include("Use o mesmo nome do seu perfil (Samuel)")
    expect(page.css(".wl-holder-form .wl-textfield").map { |i| i["placeholder"] }).to eq([ "Nome completo", "CPF (000.000.000-00)" ])
  end

  it "mimo recebido nos últimos 2 dias aparece como ainda não liberado" do
    allow(MimoNotificationService).to receive(:call)
    user.create_wallet!(balance_cents: 40_000)
    sender = create(:user, onboarding_completed: true)
    sender.create_wallet!(balance_cents: 10_000)
    MimoWalletPaymentService.call(sender: sender, receiver: user, selection: MimoSelection.custom(label: "Um chopp", amount_cents: 10_000))

    get "/carteira/sacar"
    page = Nokogiri::HTML(response.body)

    expect(page.at_css('[data-controller="wallet"]')["data-wallet-available-value"]).to eq("40000")
    expect(page.at_css(".wl-on-hold").text.squish).to eq("R$ 88,00 de mimos recebidos liberam para saque 2 dias depois do recebimento.")
  end

  it "sem chave salva: CPF escolhido e campo vazio" do
    get "/carteira/sacar"
    page = Nokogiri::HTML(response.body)

    expect(page.at_css(".wl-keytile.is-active").text.squish).to eq("CPF")
    expect(page.at_css("#wl-key")["value"]).to be_blank
    expect(page.at_css("#wl-key")["placeholder"]).to eq("000.000.000-00")
    expect(page.at_css(".wl-submit").text.squish).to eq("Sacar")
  end
end
