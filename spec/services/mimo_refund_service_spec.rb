require "rails_helper"

# Passo 11.2: estorno de Mimo pago por Pix do Inter (sem mercado_pago_payment_id).
RSpec.describe MimoRefundService do
  let!(:free)    { create(:plan, :free) }
  let(:sender)   { create(:user, plan: free) }
  let(:receiver) { create(:user, plan: free) }

  def completed_mimo(payment: nil)
    MimoTransaction.create!(sender: sender, receiver: receiver, item_label: "rosa", tier: "simples",
                            price_cents: 1_000, receiver_value_cents: 880, status: "completed", payment: payment)
  end

  before { receiver.create_wallet!(balance_cents: 880, lifetime_earned_cents: 880) }

  it "Pix do Inter: tira de quem recebeu e devolve o valor pago para a carteira de quem enviou" do
    payment = Payment.create!(user: sender, payment_type: "mimo_purchase")
    payment.update_columns(provider: "inter", pix_txid: "txid#{SecureRandom.hex(8)}")
    mimo = completed_mimo(payment: payment)

    described_class.call(mimo_transaction: mimo, reason: "teste")

    expect(mimo.reload.status).to eq("refunded")
    expect(receiver.wallet.reload.balance_cents).to eq(0)
    expect(sender.reload.wallet.balance_cents).to eq(1_000)
  end

  it "Mercado Pago: estorna no cartão/Pix do MP e não credita a carteira de novo" do
    payment = Payment.create!(user: sender, payment_type: "mimo_purchase")
    payment.update_columns(mercado_pago_payment_id: "123456")
    mimo = completed_mimo(payment: payment)
    refund = double(create: { "status" => 201, "response" => { "id" => 1 } })
    allow(Mercadopago::SDK).to receive(:new).and_return(double(refund: refund))
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("MERCADO_PAGO_ACCESS_TOKEN").and_return("TEST-token")

    described_class.call(mimo_transaction: mimo)

    expect(refund).to have_received(:create).with("123456")
    expect(receiver.wallet.reload.balance_cents).to eq(0)
    expect(sender.reload.wallet&.balance_cents.to_i).to eq(0)
  end

  it "pago com o saldo da carteira: volta para o saldo de quem enviou" do
    mimo = completed_mimo

    described_class.call(mimo_transaction: mimo)

    expect(sender.reload.wallet.balance_cents).to eq(1_000)
  end
end
