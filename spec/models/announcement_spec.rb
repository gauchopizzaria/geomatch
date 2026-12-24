require "rails_helper"

RSpec.describe Announcement, type: :model do
  let(:admin) { create(:user, admin: true) }

  def announcement(**attrs)
    Announcement.create!({ title: "Novidade", body: "Texto", status: "sent", sent_at: Time.current, sent_by: admin,
                           category: "service" }.merge(attrs))
  end

  describe "validações" do
    it "título e mensagem obrigatórios, com limite de tamanho" do
      expect(Announcement.new(title: "", body: "x")).not_to be_valid
      expect(Announcement.new(title: "x", body: "")).not_to be_valid
      expect(Announcement.new(title: "x" * 61, body: "x")).not_to be_valid
      expect(Announcement.new(title: "x", body: "x" * 501)).not_to be_valid
      expect(Announcement.new(title: "x", body: "x")).to be_valid
    end

    it "link: só página do site (/...) ou https" do
      expect(Announcement.new(title: "x", body: "x", link_url: "/plans")).to be_valid
      expect(Announcement.new(title: "x", body: "x", link_url: "https://geomatchbr.com/blog")).to be_valid
      expect(Announcement.new(title: "x", body: "x", link_url: "http://site.com")).not_to be_valid
      expect(Announcement.new(title: "x", body: "x", link_url: "javascript:alert(1)")).not_to be_valid
      expect(Announcement.new(title: "x", body: "x", link_url: "//malicioso.com")).not_to be_valid
    end

    it "precisa de pelo menos um jeito de enviar" do
      expect(Announcement.new(title: "x", body: "x", send_push: false, show_in_app: false)).not_to be_valid
    end
  end

  describe ".audience / .push_audience" do
    it "todas as contas menos banidas e congeladas; push só de quem tem aparelho" do
      plain  = create(:user)
      iphone = create(:user).tap { |u| u.update_columns(apns_token: "a") }
      droid  = create(:user).tap { |u| u.update_columns(fcm_token: "f") }
      web    = create(:user).tap { |u| PushSubscription.create!(user: u, endpoint: "https://push/1", p256dh: "p", auth: "a") }
      banned = create(:user, banned_at: Time.current).tap { |u| u.update_columns(apns_token: "b") }
      frozen = create(:user).tap { |u| u.update_columns(frozen_at: Time.current, fcm_token: "z") }

      expect(Announcement.audience).to include(plain, iphone, droid, web, admin)
      expect(Announcement.audience).not_to include(banned, frozen)
      expect(Announcement.push_audience).to contain_exactly(iphone, droid, web)
    end
  end

  describe ".pending_for (folha Novidade)" do
    let(:user) { create(:user).tap { |u| u.update_columns(created_at: 60.days.ago) } }

    it "o mais recente que a pessoa ainda não viu" do
      older = announcement(title: "Antigo", sent_at: 2.days.ago)
      newer = announcement(title: "Novo", sent_at: 1.day.ago)

      expect(Announcement.pending_for(user)).to eq(newer)

      AnnouncementView.create!(announcement: newer, user: user)
      expect(Announcement.pending_for(user)).to eq(older)

      AnnouncementView.create!(announcement: older, user: user)
      expect(Announcement.pending_for(user)).to be_nil
    end

    it "não mostra aviso de antes da conta existir, velho demais, ou só de push" do
      newcomer = create(:user)
      announcement(sent_at: 1.day.ago)
      expect(Announcement.pending_for(newcomer)).to be_nil

      announcement(sent_at: 40.days.ago)
      announcement(sent_at: 1.hour.ago, show_in_app: false)
      expect(Announcement.pending_for(user).sent_at).to be_within(1.minute).of(1.day.ago)
    end
  end

  it "push vai para o link do site, ou para o início se o link for externo" do
    expect(Announcement.new(link_url: "/plans").push_url).to eq("/plans")
    expect(Announcement.new(link_url: "https://x.com").push_url).to eq("/")
    expect(Announcement.new.push_url).to eq("/")
  end

  it "folha: dados para o layout e para o ActionCable (prévia sem id)" do
    a = announcement(link_url: "https://geomatchbr.com/blog")

    expect(a.sheet_payload).to include(kind: "announcement", id: a.id, title: "Novidade", body: "Texto",
                                       link_url: "https://geomatchbr.com/blog", link_label: "Ver novidade", external: true)
    expect(a.sheet_payload(preview: true)[:id]).to be_nil
  end
end
