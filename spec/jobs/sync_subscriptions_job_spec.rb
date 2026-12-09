require "rails_helper"

RSpec.describe SyncSubscriptionsJob, type: :job do
  let!(:free) { create(:plan, :free) }
  let(:gold) { create(:plan, code: "gold", name: "Gold", price_cents: 4799) }
  let(:user) { create(:user, plan: free) }
  let(:service) { instance_double(MercadoPago::SubscriptionService) }

  def subscription(**attrs)
    user.subscriptions.create!({ plan: gold, amount_cents: 4799, mp_preapproval_id: SecureRandom.hex(4) }.merge(attrs))
  end

  before { allow(MercadoPago::SubscriptionService).to receive(:new).and_return(service) }

  it "confere as que podem ter mudado sem webhook; uma falha não para as outras" do
    due        = subscription(status: "authorized", next_payment_date: 2.hours.ago, last_synced_at: 1.hour.ago)
    fresh      = subscription(status: "pending")
    stale      = subscription(status: "authorized", next_payment_date: 10.days.from_now, last_synced_at: 2.days.ago)
    up_to_date = subscription(status: "authorized", next_payment_date: 10.days.from_now, last_synced_at: 1.hour.ago)
    cancelled  = subscription(status: "cancelled")
    synced = []
    allow(service).to receive(:sync!) do |sub|
      synced << sub.id
      raise MercadoPago::SubscriptionClient::ProviderError, "timeout" if sub == due
    end

    described_class.perform_now

    expect(synced).to contain_exactly(due.id, fresh.id, stale.id)
    expect(synced).not_to include(up_to_date.id, cancelled.id)
  end
end
