require "rails_helper"

# /admin/saques — aprovar, recusar, dar baixa e reenviar o Pix dos saques
RSpec.describe "Admin · Saques", type: :request do
  let(:admin) { create(:user, admin: true, onboarding_completed: true) }
  let(:user)  { create(:user, username: "Maria Clara", onboarding_completed: true) }
  let(:cpf)   { "529.982.247-25" }

  def withdrawal(amount_cents: 35_000)
    user.create_wallet!(balance_cents: amount_cents, pix_key: cpf, pix_key_type: "cpf", payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725")
    WithdrawalService.request!(user: user, amount_cents: amount_cents)
  end

  before do
    allow(MpTransferService).to receive(:call)
    sign_in admin, scope: :user
    pass_admin_mfa!(admin) # código do celular (item 8 do painel)
  end

  it "só admin entra" do
    sign_in user, scope: :user

    get "/admin/saques"

    expect(response).to redirect_to(root_path)
  end

  it "lista os pedidos aguardando com valor, chave Pix e o modo manual" do
    wr = withdrawal

    get "/admin/saques"
    page = Nokogiri::HTML(response.body)

    row = page.at_css("#saque-#{wr.id}")
    expect(row.text).to include("Maria Clara", "R$ 350,00", cpf)
    expect(row.at_css("form[action^='/admin/saques/#{wr.id}/approve'] button").text).to eq("Aprovar")
    expect(page.text).to include("Envio manual")
  end

  it "aprovar enfileira o envio do Pix" do
    wr = withdrawal

    expect { patch "/admin/saques/#{wr.id}/approve" }.to have_enqueued_job(ProcessWithdrawalJob).with(wr.id)

    expect(wr.reload).to be_approved
    expect(wr.processed_by).to eq(admin)
    expect(response).to redirect_to("/admin/saques?status=approved")
  end

  it "recusar devolve o valor ao saldo e guarda o motivo" do
    wr = withdrawal

    patch "/admin/saques/#{wr.id}/reject", params: { reason: "Chave de outra pessoa" }

    expect(wr.reload).to be_rejected
    expect(wr.admin_notes).to eq("Chave de outra pessoa")
    expect(user.wallet.reload.available_balance_cents).to eq(35_000)
  end

  it "modo manual: marcar como pago dá baixa no saldo" do
    wr = withdrawal
    WithdrawalService.approve!(wr, admin: admin)

    patch "/admin/saques/#{wr.id}/mark_paid"

    expect(wr.reload).to be_paid
    expect(user.wallet.reload).to have_attributes(balance_cents: 0, pending_withdrawal_cents: 0)
  end

  it "Pix com o Mercado Pago em andamento: não deixa marcar como pago na mão" do
    wr = withdrawal
    WithdrawalService.approve!(wr, admin: admin)
    wr.update!(payout_external_id: "POP01", payout_status: "pending")

    patch "/admin/saques/#{wr.id}/mark_paid"

    expect(wr.reload).to be_approved
    expect(flash[:alert]).to include("Atualizar status")
  end

  it "Atualizar status: quando o Mercado Pago confirma, dá baixa" do
    wr = withdrawal
    WithdrawalService.approve!(wr, admin: admin)
    wr.update!(payout_external_id: "POP01", payout_status: "pending", payout_provider: "mercado_pago")
    adapter = instance_double(PixPayout::MercadoPagoAdapter, name: "mercado_pago", enabled?: true)
    allow(PixPayoutService).to receive(:adapter).and_return(adapter)
    allow(adapter).to receive(:fetch_status).and_return(PixPayoutService::Result.new(status: :succeeded, external_id: "POP01"))

    patch "/admin/saques/#{wr.id}/refresh"

    expect(wr.reload).to be_paid
    expect(flash[:notice]).to include("Pix enviado")
  end

  it "Tentar de novo: só para envio que falhou" do
    wr = withdrawal
    WithdrawalService.approve!(wr, admin: admin)
    wr.update!(payout_status: "failed", payout_error: "invalid_chave_pix")

    expect { patch "/admin/saques/#{wr.id}/retry_payout" }
      .to have_enqueued_job(ProcessWithdrawalJob).with(wr.id, retry_payout: true)

    wr.update!(payout_status: "pending", payout_external_id: "POP02")
    patch "/admin/saques/#{wr.id}/retry_payout"
    expect(flash[:alert]).to be_present
  end

  it "o menu do admin mostra quantos saques aguardam" do
    withdrawal

    get "/admin/saques"

    link = Nokogiri::HTML(response.body).at_css("aside a[href='/admin/saques']")
    expect(link.text.squish).to eq("Saques 1")
  end

  it "mostra o titular informado e devolve para a carteira um aprovado que falhou" do
    wr = withdrawal
    WithdrawalService.approve!(wr, admin: admin)
    wr.update!(payout_status: "failed", payout_error: "chave inexistente")

    get "/admin/saques", params: { status: "approved" }
    row = Nokogiri::HTML(response.body).at_css("#saque-#{wr.id}")
    expect(row.text).to include("Titular Teste", "•••.982.247-••")
    expect(row.at_css("input[type=submit][value='Devolver para a carteira']")).to be_present

    expect { patch "/admin/saques/#{wr.id}/return_to_wallet", params: { reason: "Chave Pix inválida", tab: "approved" } }
      .to have_enqueued_job(WithdrawalNotificationJob).with(wr.id, "returned")

    expect(flash[:notice]).to include("voltaram para a carteira")
    expect(wr.reload).to have_attributes(status: "rejected", payout_status: "returned")
    expect(user.wallet.reload).to have_attributes(balance_cents: 35_000, pending_withdrawal_cents: 0)
  end

  describe "saque mínimo" do
    it "mostra o valor atual e muda pelo painel, valendo na hora" do
      get "/admin/saques"
      expect(Nokogiri::HTML(response.body).at_css("#withdrawal-minimum")["value"]).to eq("300,00")

      patch "/admin/saques/minimum", params: { minimum: "5,00", tab: "approved" }

      expect(response).to redirect_to("/admin/saques?status=approved")
      expect(flash[:notice]).to include("R$5,00").or include("R$ 5,00")
      expect(WithdrawalService.minimum_amount_cents).to eq(500)

      user.create_wallet!(balance_cents: 600, pix_key: cpf, pix_key_type: "cpf", payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725")
      expect(WithdrawalService.request!(user: user, amount_cents: 500).amount_cents).to eq(500)
    end

    it "aceita 300, 300,00 e 1.000,50" do
      expect(Admin::WithdrawalsController.parse_brl_cents("300")).to eq(30_000)
      expect(Admin::WithdrawalsController.parse_brl_cents("300,00")).to eq(30_000)
      expect(Admin::WithdrawalsController.parse_brl_cents("R$ 1.000,50")).to eq(100_050)
      expect(Admin::WithdrawalsController.parse_brl_cents("5.5")).to eq(550)
      expect(Admin::WithdrawalsController.parse_brl_cents("abc")).to be_nil
    end

    it "recusa zero e valores absurdos" do
      patch "/admin/saques/minimum", params: { minimum: "0" }
      expect(flash[:alert]).to include("maior que zero")

      patch "/admin/saques/minimum", params: { minimum: "30000000" }
      expect(flash[:alert]).to include("não pode passar")
      expect(WithdrawalService.minimum_amount_cents).to eq(30_000)
    end

    it "usuário comum não muda" do
      sign_in user, scope: :user
      patch "/admin/saques/minimum", params: { minimum: "1" }
      expect(WithdrawalService.minimum_amount_cents).to eq(30_000)
    end
  end

  describe "com o Banco Inter (envio automático)" do
    before do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("PIX_PAYOUT_PROVIDER").and_return("inter")
      allow_any_instance_of(PixPayout::InterAdapter).to receive(:enabled?).and_return(true)
      allow_any_instance_of(PixPayout::InterAdapter).to receive(:balance_cents).and_return(10_000)
    end

    it "mostra o modo, o saldo do Inter e avisa quando ele não cobre os aprovados" do
      wr = withdrawal
      wr.update!(processed_by: admin)
      wr.approve!

      get "/admin/saques", params: { status: "approved" }

      expect(response.body).to include("Envio automático ligado (Banco Inter, produção)")
      expect(response.body).to include("Saldo no Banco Inter:", "R$ 100,00", "não cobre os saques aprovados")
    end

    it "Pix esperando aprovação no Internet Banking aparece com a instrução, sem Marcar como pago" do
      wr = withdrawal
      wr.update!(processed_by: admin)
      wr.approve!
      wr.update!(payout_provider: "inter", payout_external_id: "c42f", payout_status: "pending",
                 payout_payload: { "response" => { "tipoRetorno" => "APROVACAO", "codigoSolicitacao" => "c42f" } })

      get "/admin/saques", params: { status: "approved" }
      row = Nokogiri::HTML(response.body).at_css("#saque-#{wr.id}")

      expect(row.text).to include("Inter c42f", "Gestão de Aprovações", "Atualizar status")
      expect(row.text).not_to include("Marcar como pago")
    end
  end
end
