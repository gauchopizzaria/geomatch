require "rails_helper"

RSpec.describe AnnouncementDeliveryJob, type: :job do
  include ActiveJob::TestHelper

  let(:admin) { create(:user, admin: true) }

  def announcement(**attrs)
    # "service" = vai para todas as contas; promoção só para quem autorizou (teste no fim)
    Announcement.create!({ title: "Nova versão", body: "Veja o que mudou", status: "sending", sent_at: Time.current,
                           sent_by: admin, category: "service" }.merge(attrs))
  end

  it "promoção: folha e push só para quem autorizou novidades e promoções" do
    allow(NotificationChannel).to receive(:broadcast_to)
    yes = create(:user).tap { |u| u.update_columns(apns_token: "y", last_seen_at: Time.current) }
    yes.record_consent!("marketing", granted: true, version: nil)
    create(:user).tap { |u| u.update_columns(apns_token: "n", last_seen_at: Time.current) } # não autorizou
    a = announcement(category: "promotional")

    described_class.perform_now(a.id)

    expect(ActionCable.server).not_to have_received(:broadcast).with("announcements", anything)
    expect(NotificationChannel).to have_received(:broadcast_to).with(yes, hash_including(id: a.id)).once
    expect(AnnouncementPushBatchJob).to have_been_enqueued.with(a.id, [ yes.id ])
  end

  before { allow(ActionCable.server).to receive(:broadcast) }

  it "abre a folha para todo mundo conectado (um broadcast) e divide o push em lotes" do
    stub_const("AnnouncementDeliveryJob::BATCH_SIZE", 2)
    users = Array.new(3) { create(:user).tap { |u| u.update_columns(apns_token: "t#{u.id}") } }
    create(:user) # sem aparelho: não entra no push
    a = announcement

    described_class.perform_now(a.id)

    expect(ActionCable.server).to have_received(:broadcast)
      .with("announcements", hash_including(kind: "announcement", id: a.id, title: "Nova versão")).once
    expect(a.reload).to have_attributes(push_recipients_count: 3, push_batches_total: 2, status: "sending")
    expect(AnnouncementPushBatchJob).to have_been_enqueued.with(a.id, users.first(2).map(&:id))
    expect(AnnouncementPushBatchJob).to have_been_enqueued.with(a.id, [ users.last.id ])
  end

  it "sem push: já fica enviado; sem folha: não faz broadcast" do
    a = announcement(send_push: false)
    described_class.perform_now(a.id)
    expect(a.reload.status).to eq("sent")
    expect(AnnouncementPushBatchJob).not_to have_been_enqueued

    b = announcement(show_in_app: false)
    described_class.perform_now(b.id)
    expect(ActionCable.server).not_to have_received(:broadcast).with("announcements", hash_including(id: b.id))
    expect(b.reload.status).to eq("sent") # ninguém com aparelho
  end

  it "repetido não envia de novo" do
    create(:user).update_columns(fcm_token: "f")
    a = announcement
    described_class.perform_now(a.id)
    described_class.perform_now(a.id)

    expect(enqueued_jobs.count { |job| job["job_class"] == "AnnouncementPushBatchJob" }).to eq(1)
  end

  it "o lote conta entregues e falhas e o último marca como enviado" do
    a = announcement
    a.update_columns(push_batches_total: 2)
    ok   = create(:user)
    fail = create(:user)
    banned = create(:user, banned_at: Time.current)
    sender = instance_double(BulkPushSender, close: nil)
    allow(BulkPushSender).to receive(:new).and_return(sender)
    delivered_to = []
    allow(sender).to receive(:deliver) do |users|
      delivered_to << users.map(&:id)
      { delivered: 1, failed: 1 }
    end

    AnnouncementPushBatchJob.perform_now(a.id, [ ok.id, fail.id, banned.id ])
    expect(delivered_to.last).to contain_exactly(ok.id, fail.id) # banida fica de fora
    expect(a.reload).to have_attributes(push_delivered_count: 1, push_failed_count: 1, push_batches_done: 1, status: "sending")

    AnnouncementPushBatchJob.perform_now(a.id, [ ok.id ])
    expect(a.reload).to have_attributes(push_delivered_count: 2, push_failed_count: 2, push_batches_done: 2, status: "sent")
    expect(a.finished_at).to be_present
    expect(BulkPushSender).to have_received(:new).with(title: "Nova versão", body: "Veja o que mudou", url: "/", tag: "announcement-#{a.id}").twice
  end
end
