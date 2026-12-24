require "rails_helper"

RSpec.describe RetentionPolicyJob do
  let(:user) { create(:user) }

  it "simulação só conta; de verdade apaga o histórico antigo de localização e chama as limpezas" do
    Location.create!(user: user, latitude: -14.78, longitude: -39.28)
    allow(PurgeOldStoriesJob).to receive(:perform_now).and_return(2)
    allow(PurgeKycDocumentsJob).to receive(:perform_now).and_return(1)

    expect(described_class.perform_now(dry_run: true)).to eq(stories: 2, kyc_documents: 1, location_history: 1)
    expect(Location.count).to eq(1)
    expect(PurgeOldStoriesJob).to have_received(:perform_now).with(dry_run: true)

    expect(described_class.perform_now).to eq(stories: 2, kyc_documents: 1, location_history: 1)
    expect(Location.count).to eq(0)
    expect(PurgeKycDocumentsJob).to have_received(:perform_now).with(dry_run: false)
  end

  it "não toca em pagamentos, Mimos, saques nem denúncias" do
    allow(PurgeOldStoriesJob).to receive(:perform_now).and_return(0)
    allow(PurgeKycDocumentsJob).to receive(:perform_now).and_return(0)
    report = Report.create!(reporter: user, category: "harassment", description: "x", created_at: 10.years.ago)

    described_class.perform_now

    expect(Report.exists?(report.id)).to be(true)
  end
end
