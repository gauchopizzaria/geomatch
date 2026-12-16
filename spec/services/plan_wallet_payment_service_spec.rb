require "rails_helper"

RSpec.describe PlanWalletPaymentService do
  include ActiveSupport::Testing::TimeHelpers

  let!(:free_plan) { create(:plan, :free) }
  let(:plus) { create(:plan, code: "plus", name: "Plus", price_cents: 2990, duration_days: 30) }
  let(:gold) { create(:plan, code: "gold", name: "Gold", price_cents: 4990, duration_days: 30) }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan) }

  def give_balance(cents, pending: 0)
    user.create_wallet!(balance_cents: cents, pending_withdrawal_cents: pending)
  end

  it "debita o saldo, ativa o plano por 30 dias e registra o pagamento aprovado" do
    give_balance(5_000)
    freeze_time do
      payment = described_class.call(user: user, plan: plus)

      expect(user.wallet.reload.balance_cents).to eq(2_010)
      expect(user.reload.plan).to eq(plus)
      expect(user.premium_until).to eq(30.days.from_now)
      expect(payment).to be_approved
      expect(payment).to be_plan_purchase
      expect(payment.provider).to eq("wallet")
      expect(payment.paid_at).to eq(Time.current)
      expect(payment.provider_payload).to eq("source" => "wallet", "amount_cents" => 2990)
    end
  end

  it "renovar o mesmo plano antes de vencer soma os dias que faltavam" do
    give_balance(5_000)
    freeze_time do
      user.update!(plan: plus, premium_until: 10.days.from_now)
      described_class.call(user: user, plan: plus)

      expect(user.reload.premium_until).to eq(40.days.from_now)
      expect(described_class.new_expiry(user, plus)).to eq(70.days.from_now)
    end
  end

  it "conta como receita de planos no admin" do
    give_balance(5_000)
    described_class.call(user: user, plan: plus)

    expect(AdminMetrics.plan_revenue_cents(1.hour.ago..1.hour.from_now)).to eq(2990)
  end

  it "saldo insuficiente não muda nada" do
    give_balance(2_000)

    expect { described_class.call(user: user, plan: plus) }
      .to raise_error(described_class::InsufficientBalanceError, "Saldo insuficiente para pagar o Plus.")
    expect(user.wallet.reload.balance_cents).to eq(2_000)
    expect(user.reload.plan).to eq(free_plan)
    expect(Payment.count).to eq(0)
  end

  it "o que está reservado em saque pedido não pode ser usado" do
    give_balance(5_000, pending: 3_000)

    expect { described_class.call(user: user, plan: plus) }.to raise_error(described_class::InsufficientBalanceError)
    expect(user.wallet.reload.balance_cents).to eq(5_000)
  end

  it "sem carteira avisa que não há saldo" do
    expect { described_class.call(user: user, plan: plus) }
      .to raise_error(described_class::InsufficientBalanceError, "Você ainda não tem saldo na carteira.")
  end

  it "se o plano não puder ser ativado, o saldo volta (tudo numa transação)" do
    give_balance(5_000)
    allow_any_instance_of(Payment).to receive(:approve!).and_raise(ActiveRecord::RecordInvalid)

    expect { described_class.call(user: user, plan: plus) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(user.wallet.reload.balance_cents).to eq(5_000)
    expect(Payment.count).to eq(0)
  end

  describe ".offer?" do
    before { give_balance(5_000) }

    it "oferece quando o saldo cobre um plano pago" do
      expect(described_class.offer?(user, plus)).to be(true)
      expect(described_class.offer?(user, gold)).to be(true)
    end

    it "não oferece plano grátis, plano inativo, saldo curto ou carteira desligada" do
      expect(described_class.offer?(user, free_plan)).to be(false)
      plus.update!(active: false)
      expect(described_class.offer?(user, plus)).to be(false)

      user.wallet.update!(balance_cents: 1_000)
      expect(described_class.offer?(user, gold)).to be(false)

      user.wallet.update!(balance_cents: 9_000)
      AppConfig.update_app_settings!("wallet_enabled" => false)
      expect(described_class.offer?(user, gold)).to be(false)
    end

    it "não oferece com assinatura ativa no cartão do mesmo plano nem para cortesia do admin" do
      Subscription.create!(user: user, plan: plus, status: "authorized", amount_cents: 2990)
      expect(described_class.offer?(user, plus)).to be(false)
      expect(described_class.offer?(user, gold)).to be(true)

      user.update!(plan: gold, premium_until: 100.years.from_now)
      expect(described_class.offer?(user, gold)).to be(false)
    end
  end
end
