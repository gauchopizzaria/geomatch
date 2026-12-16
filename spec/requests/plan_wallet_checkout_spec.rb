require "rails_helper"

# Renovar/comprar plano com o saldo da carteira: botões em /plans e Meu Perfil,
# POST /checkout/saldo e a linha no extrato da carteira
RSpec.describe "Plano pago com o saldo da carteira", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let!(:plus) { create(:plan, code: "plus", name: "Plus", price_cents: 2990, duration_days: 30) }
  let!(:gold) { create(:plan, code: "gold", name: "Gold", price_cents: 4990, duration_days: 30) }
  let(:user) { create(:user, onboarding_completed: true, plan: plus, premium_until: 5.days.from_now) }

  before { sign_in user, scope: :user }

  def card(code)
    Nokogiri::HTML(response.body).at_css("#plano-#{code}")
  end

  it "/plans mostra Renovar no plano atual e Pagar 1 mês nos outros, com o saldo" do
    user.create_wallet!(balance_cents: 6_000)
    get "/plans"

    renew = card("plus").at_css("form[action^='/checkout/saldo'] .pl-wallet")
    expect(renew.at_css("strong").text).to eq("Renovar com o saldo")
    expect(renew.at_css("small").text).to eq("Saldo disponível: R$ 60,00")
    expect(renew.at_css("em").text).to eq("R$ 29,90")
    expect(renew.parent["data-turbo-confirm"])
      .to eq("Renovar o Plus por R$ 29,90 usando o saldo da carteira? Ele fica ativo até #{(user.premium_until + 30.days).strftime('%d/%m/%Y')}.")
    expect(renew.parent["action"]).to include("from=planos", "plan_id=#{plus.id}")

    expect(card("gold").at_css(".pl-wallet strong").text).to eq("Pagar 1 mês com o saldo")
    expect(card("free").at_css(".pl-wallet")).to be_nil
  end

  it "sem saldo suficiente não mostra o botão; no plano atual avisa e leva para Adicionar saldo" do
    user.create_wallet!(balance_cents: 1_000)
    get "/plans"

    expect(Nokogiri::HTML(response.body).css(".pl-wallet")).to be_empty
    note = card("plus").at_css(".pl-wallet-short")
    expect(note.text.squish).to eq("Seu saldo (R$ 10,00) ainda não cobre a renovação. Adicionar saldo")
    expect(note.at_css("a")["href"]).to eq("/mimos/depositar")
  end

  it "Meu Perfil mostra Renovar com o saldo no cartão Seu plano" do
    user.create_wallet!(balance_cents: 3_000)
    get "/meu-perfil"

    button = Nokogiri::HTML(response.body).at_css(".me-plan-card .me-plan-wallet .pl-wallet")
    expect(button.at_css("strong").text).to eq("Renovar com o saldo")
    expect(button.parent["action"]).to include("from=perfil")
  end

  context "no plano grátis" do
    let(:user) { create(:user, onboarding_completed: true, plan: free_plan) }

    it "Meu Perfil oferece ativar cada plano que o saldo cobre" do
      user.create_wallet!(balance_cents: 6_000)
      get "/meu-perfil"

      buttons = Nokogiri::HTML(response.body).css(".me-plan-card .me-plan-wallet .pl-wallet")
      expect(buttons.map { |b| b.at_css("strong").text }).to eq([ "Ativar o Plus", "Ativar o Gold" ])
      expect(buttons.first.parent["data-turbo-confirm"]).to start_with("Ativar o Plus por R$ 29,90 usando o saldo da carteira?")
    end

    it "Meu Perfil só mostra o que o saldo cobre" do
      user.create_wallet!(balance_cents: 3_000)
      get "/meu-perfil"

      buttons = Nokogiri::HTML(response.body).css(".me-plan-wallet .pl-wallet")
      expect(buttons.map { |b| b.at_css("strong").text }).to eq([ "Ativar o Plus" ])
    end

    it "sem saldo suficiente, Meu Perfil avisa que dá para ativar com o saldo" do
      get "/meu-perfil"

      note = Nokogiri::HTML(response.body).at_css(".me-plan-wallet .pl-wallet-short")
      expect(note.text.squish)
        .to eq("Ative o Plus ou Gold com o saldo da carteira. Seu saldo: R$ 0,00 (o Plus custa R$ 29,90). Adicionar saldo")
      expect(note.at_css("a")["href"]).to eq("/mimos/depositar")
    end

    it "/plans mostra Pagar 1 mês com o saldo e, sem saldo, o aviso em cada plano pago" do
      user.create_wallet!(balance_cents: 3_000)
      get "/plans"

      expect(card("plus").at_css(".pl-wallet strong").text).to eq("Pagar 1 mês com o saldo")
      expect(card("gold").at_css(".pl-wallet")).to be_nil
      expect(card("gold").at_css(".pl-wallet-short").text.squish)
        .to eq("Dá para pagar com o saldo da carteira: hoje você tem R$ 30,00. Adicionar saldo")
      expect(card("free").at_css(".pl-wallet, .pl-wallet-short")).to be_nil
    end

    it "ativa o plano a partir de hoje" do
      user.create_wallet!(balance_cents: 6_000)

      post "/checkout/saldo", params: { plan_id: gold.id, from: "perfil" }

      expect(response).to redirect_to(my_profile_path)
      expect(user.reload.plan).to eq(gold)
      expect(user.premium_until).to be_within(1.minute).of(30.days.from_now)
      expect(user.wallet.balance_cents).to eq(1_010)
    end
  end

  it "renova, avisa e volta para a tela de origem" do
    user.create_wallet!(balance_cents: 6_000)
    expected = (user.premium_until + 30.days).strftime("%d/%m/%Y")

    post "/checkout/saldo", params: { plan_id: plus.id, from: "perfil" }

    expect(response).to redirect_to(my_profile_path)
    expect(flash[:notice]).to eq("Pronto! Seu Plus está ativo até #{expected}. R$ 29,90 saiu do saldo da carteira.")
    expect(user.wallet.reload.balance_cents).to eq(3_010)
  end

  it "saldo insuficiente volta com o aviso e não cobra" do
    user.create_wallet!(balance_cents: 1_000)

    post "/checkout/saldo", params: { plan_id: gold.id }

    expect(response).to redirect_to(plans_path)
    expect(flash[:alert]).to eq("Saldo insuficiente para pagar o Gold.")
    expect(user.reload.plan).to eq(plus)
  end

  it "o pagamento aparece no extrato da carteira como saída" do
    user.create_wallet!(balance_cents: 6_000)
    post "/checkout/saldo", params: { plan_id: plus.id }

    get "/wallet/transactions"
    entry = response.parsed_body["transactions"].find { |t| t["type"] == "plan" }
    expect(entry).to include("amount_cents" => -2990, "description" => "Plano Plus", "detail" => "30 dias", "settled" => true)
  end

  it "exige login" do
    sign_out :user
    post "/checkout/saldo", params: { plan_id: plus.id }
    expect(response).to redirect_to(new_user_session_path)
  end
end
