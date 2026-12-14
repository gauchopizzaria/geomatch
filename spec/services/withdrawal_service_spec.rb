require "rails_helper"

# Regras da tela "Como funcionam os Mimos?": saque a partir de R$ 300, via Pix, para uma
# chave no próprio CPF; mimo recebido só pode ser sacado 2 dias depois.
RSpec.describe WithdrawalService do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:cpf)  { "529.982.247-25" } # CPF válido (dígitos verificadores certos)

  describe "valor mínimo de saque" do
    it "é R$ 300,00" do
      expect(described_class::MINIMUM_AMOUNT_CENTS).to eq(30_000)
    end

    it "aceita um saque de exatamente R$ 300,00" do
      user.create_wallet!(balance_cents: 30_000, pix_key: cpf, pix_key_type: "cpf", payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725")

      request = described_class.request!(user: user, amount_cents: 30_000)

      expect(request).to be_persisted
      expect(request.amount_cents).to eq(30_000)
      expect(user.reload.wallet.pending_withdrawal_cents).to eq(30_000)
    end

    it "recusa abaixo do mínimo" do
      user.create_wallet!(balance_cents: 100_000, pix_key: cpf, pix_key_type: "cpf", payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725")

      expect { described_class.request!(user: user, amount_cents: 29_999) }
        .to raise_error(described_class::MinimumAmountError, /R\$ 300,00/)
    end
  end

  describe "titular e tipos de chave Pix" do
    let(:user) { create(:user, username: "Maria Clara") }

    before { user.create_wallet!(balance_cents: 90_000) }

    def request!(**args)
      described_class.request!(user: user, amount_cents: 30_000, **args)
    end

    it "no 1º saque exige nome completo e CPF, e o nome precisa ser o do perfil" do
      expect { request!(pix_key: "maria@email.com", pix_key_type: "email") }
        .to raise_error(described_class::HolderIdentityError, /nome completo e CPF/)
      expect { request!(pix_key: "maria@email.com", pix_key_type: "email", holder_name: "Maria", holder_cpf: cpf) }
        .to raise_error(described_class::HolderIdentityError, /sobrenome/)
      expect { request!(pix_key: "maria@email.com", pix_key_type: "email", holder_name: "Joana Souza", holder_cpf: cpf) }
        .to raise_error(described_class::HolderIdentityError, /mesmo do seu perfil \(Maria\)/)
      expect { request!(pix_key: "maria@email.com", pix_key_type: "email", holder_name: "Maria Souza", holder_cpf: "529.982.247-26") }
        .to raise_error(described_class::HolderIdentityError, /CPF inválido/)
    end

    it "aceita e-mail, celular e aleatória; guarda o titular (CPF criptografado) e a chave" do
      req = request!(pix_key: " Maria@Email.com ", pix_key_type: "email", holder_name: "Mária Clara Souza", holder_cpf: cpf)

      expect(req).to have_attributes(pix_key: "maria@email.com", pix_key_type: "email", holder_name: "Mária Clara Souza", holder_cpf: "52998224725")
      wallet = user.wallet.reload
      expect(wallet).to have_attributes(payout_holder_name: "Mária Clara Souza", payout_holder_cpf: "52998224725", pix_key: "maria@email.com")
      raw = UserWallet.connection.select_value("SELECT payout_holder_cpf FROM user_wallets WHERE id = '#{wallet.id}'")
      expect(raw).not_to include("52998224725")

      req.update_columns(created_at: 2.days.ago) # passa da janela de 24h
      expect(request!(pix_key: "(73) 99999-1234", pix_key_type: "phone")).to have_attributes(pix_key: "+5573999991234")
      WithdrawalRequest.update_all(created_at: 2.days.ago)
      evp = "123e4567-e89b-12d3-a456-426614174000"
      expect(request!(pix_key: evp.upcase, pix_key_type: "random")).to have_attributes(pix_key: evp)
    end

    it "titular fica travado: dados novos no pedido são ignorados" do
      user.wallet.update!(payout_holder_name: "Maria Clara Souza", payout_holder_cpf: "52998224725")

      req = request!(pix_key: "maria@email.com", pix_key_type: "email", holder_name: "Outra Pessoa", holder_cpf: "11144477735")

      expect(req).to have_attributes(holder_name: "Maria Clara Souza", holder_cpf: "52998224725")
    end

    it "chave CPF precisa ser o CPF do titular" do
      user.wallet.update!(payout_holder_name: "Maria Clara Souza", payout_holder_cpf: "52998224725")

      expect { request!(pix_key: "111.444.777-35", pix_key_type: "cpf") }
        .to raise_error(described_class::HolderIdentityError, /seu CPF/)
      expect(request!(pix_key: cpf, pix_key_type: "cpf")).to have_attributes(pix_key: "52998224725")
    end

    it "recusa chave inválida e tipos não aceitos" do
      user.wallet.update!(payout_holder_name: "Maria Clara Souza", payout_holder_cpf: "52998224725")

      expect { request!(pix_key: "maria@", pix_key_type: "email") }.to raise_error(described_class::MissingPixKeyError, /inválida/)
      expect { request!(pix_key: "123", pix_key_type: "phone") }.to raise_error(described_class::MissingPixKeyError, /inválida/)
      expect { request!(pix_key: "12.345.678/0001-90", pix_key_type: "cnpj") }.to raise_error(described_class::MissingPixKeyError, /CPF, celular/)
    end

    it "valida os dígitos do CPF" do
      expect(described_class.valid_cpf?("529.982.247-25")).to be(true)
      expect(described_class.valid_cpf?("111.111.111-11")).to be(false)
      expect(described_class.valid_cpf?("123")).to be(false)
    end
  end

  describe "devolver para a carteira (admin)" do
    let(:admin) { create(:user, admin: true) }
    let(:req) do
      user.create_wallet!(balance_cents: 30_000, pix_key: cpf, pix_key_type: "cpf", payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725")
      described_class.request!(user: user, amount_cents: 30_000).tap { |r| described_class.approve!(r, admin: admin) }
    end

    it "libera o valor, guarda o motivo e avisa o usuário" do
      req.update!(payout_status: "failed", payout_error: "chave inexistente")

      expect { described_class.return_to_wallet!(req, admin: admin, reason: "Chave Pix inválida") }
        .to have_enqueued_job(WithdrawalNotificationJob).with(req.id, "returned")

      expect(req.reload).to have_attributes(status: "rejected", payout_status: "returned", admin_notes: "Chave Pix inválida")
      expect(user.wallet.reload).to have_attributes(balance_cents: 30_000, pending_withdrawal_cents: 0)
    end

    it "não devolve Pix pago nem em andamento no banco" do
      allow(PixPayoutService).to receive(:provider_key).and_return("inter")
      req.update!(payout_status: "pending", payout_provider: "inter", payout_external_id: "c1")
      expect { described_class.return_to_wallet!(req, admin: admin) }.to raise_error(described_class::InvalidStateError, /processando/)

      req.update!(payout_status: "succeeded")
      expect { described_class.return_to_wallet!(req, admin: admin) }.to raise_error(described_class::InvalidStateError, /já foi pago/)
    end
  end

  describe "mimo recebido só pode ser sacado 2 dias depois" do
    let(:sender) { create(:user) }
    let(:item) do
      MimoItem.create!(name: "Coroa", icon: "👑", category: "vip", active: true, price_cents: 99_990, receiver_value_cents: 0,
                       tiers: MimoItem::TIER_KEYS.map { |key| { "key" => key, "label" => key, "price_cents" => 40_000 } })
    end

    before do
      allow(MimoNotificationService).to receive(:call)
      user.create_wallet!(balance_cents: 30_000, pix_key: cpf, pix_key_type: "cpf", payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725")
      sender.create_wallet!(balance_cents: 40_000)
      MimoWalletPaymentService.call(sender: sender, receiver: user, selection: MimoSelection.from_item(item, "simples"))
    end

    it "o valor do mimo recebido hoje fica de fora do que dá para sacar" do
      wallet = user.reload.wallet

      expect(wallet.balance_cents).to eq(65_200)         # 300 + 352 (88% de 400)
      expect(wallet.on_hold_cents).to eq(35_200)
      expect(wallet.withdrawable_cents).to eq(30_000)
      expect { described_class.request!(user: user, amount_cents: 40_000) }
        .to raise_error(described_class::InsufficientBalanceError, /2 dias/)
    end

    it "depois de 2 dias, libera" do
      travel 2.days + 1.minute do
        request = described_class.request!(user: user, amount_cents: 65_200)

        expect(request.amount_cents).to eq(65_200)
      end
    end
  end

  describe "regras que continuam valendo" do
    before { user.create_wallet!(balance_cents: 60_000, pix_key: cpf, pix_key_type: "cpf", payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725") }

    it "recusa saque maior que o saldo disponível" do
      expect { described_class.request!(user: user, amount_cents: 70_000) }
        .to raise_error(described_class::InsufficientBalanceError)
    end

    it "recusa um segundo saque dentro de 24h" do
      described_class.request!(user: user, amount_cents: 30_000)

      expect { described_class.request!(user: user, amount_cents: 30_000) }
        .to raise_error(described_class::RateLimitedError)
    end

    it "exige chave PIX cadastrada" do
      user.wallet.update!(pix_key: nil, pix_key_type: nil)

      expect { described_class.request!(user: user, amount_cents: 30_000) }
        .to raise_error(described_class::MissingPixKeyError)
    end
  end
end
