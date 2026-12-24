require "rails_helper"

# Folha "Novidade" no app (aviso em massa do admin)
RSpec.describe "Folha Novidade", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:admin) { create(:user, admin: true) }
  let(:me)    { create(:user, onboarding_completed: true, plan: free_plan).tap { |u| u.update_columns(created_at: 3.days.ago) } }
  let!(:announcement) do
    Announcement.create!(title: "Chegou o áudio", body: "Segure o microfone.\nSolte para enviar.", link_url: "/matches",
                         link_label: "Abrir o chat", status: "sent", sent_at: 1.hour.ago, sent_by: admin, category: "service")
  end

  before { sign_in me, scope: :user }

  def sheet
    Nokogiri::HTML(response.body).at_css("[data-controller='announcement-sheet']")
  end

  it "aviso ainda não visto: a folha vem pronta para abrir, com título, texto e botão" do
    get "/meu-perfil"

    data = JSON.parse(sheet["data-announcement-sheet-pending-value"])
    expect(data).to include("id" => announcement.id, "title" => "Chegou o áudio", "link_url" => "/matches", "link_label" => "Abrir o chat")
    expect(sheet.at_css(".an-title").text).to eq("Chegou o áudio")
    expect(sheet.at_css(".an-body").text).to eq("Segure o microfone.\nSolte para enviar.")
    expect(sheet.at_css("a.an-link")["href"]).to eq("/matches")
  end

  it "fechar grava que viu (uma vez só) e a folha não volta" do
    post "/novidades/#{announcement.id}/visto"
    post "/novidades/#{announcement.id}/visto"

    expect(response).to have_http_status(:no_content)
    expect(AnnouncementView.where(user: me, announcement: announcement).count).to eq(1)

    get "/meu-perfil"
    expect(sheet["data-announcement-sheet-pending-value"]).to be_blank
    expect(sheet.at_css("a.an-link")["hidden"]).not_to be_nil # pronta para um aviso ao vivo
  end

  it "aviso inexistente: 404; sem login: não grava" do
    post "/novidades/999999/visto"
    expect(response).to have_http_status(:not_found)

    sign_out me
    post "/novidades/#{announcement.id}/visto"
    expect(AnnouncementView.count).to eq(0)
  end

  it "sem login não há folha" do
    sign_out me
    get "/"
    expect(response.body).not_to include("announcement-sheet")
  end
end
