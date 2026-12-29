require "rails_helper"

# /admin/avisos — aviso em massa (ex.: nova atualização) para todas as contas
RSpec.describe "Admin · Avisos", type: :request do
  include ActiveJob::TestHelper

  let(:admin) { create(:user, username: "Admin", admin: true, onboarding_completed: true) }
  let(:params) do
    { announcement: { title: "Chegou o áudio no chat 🎙️", body: "Segure o microfone para gravar.\nSolte para enviar.",
                      link_url: "/matches", link_label: "Abrir o chat", send_push: "1", show_in_app: "1", category: "service" } }
  end

  before do
    sign_in admin, scope: :user
    pass_admin_mfa!(admin) # código do celular (item 8 do painel)
  end

  it "só admin entra" do
    sign_in create(:user, onboarding_completed: true), scope: :user

    get "/admin/avisos"
    expect(response).to redirect_to(root_path)

    post "/admin/avisos", params: params
    expect(response).to redirect_to(root_path)
    expect(Announcement.count).to eq(0)
  end

  it "mostra o formulário, quantas contas recebem e o link no menu" do
    create(:user, onboarding_completed: true)
    create(:user, onboarding_completed: true, banned_at: Time.current)
    create(:user, onboarding_completed: true).tap { |u| u.update_columns(apns_token: "tok") }

    get "/admin/avisos"

    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("#announcement-send-all").text.squish).to eq("Enviar para todos (3 contas)") # admin + 2 (banida fica de fora)
    expect(page.text.squish).to include("Vai para 3 contas", "1 conta tem push ativo")
    expect(page.at_css("aside a[href='/admin/avisos']").text.squish).to eq("Avisos para todos")
  end

  it "Enviar para todos: grava o aviso e dispara a entrega em segundo plano" do
    expect {
      post "/admin/avisos", params: params
    }.to change(Announcement, :count).by(1)

    announcement = Announcement.last
    expect(announcement).to have_attributes(
      title: "Chegou o áudio no chat 🎙️", body: "Segure o microfone para gravar.\nSolte para enviar.",
      link_url: "/matches", link_label: "Abrir o chat", send_push: true, show_in_app: true,
      status: "sending", sent_by: admin, recipients_count: 1
    )
    expect(announcement.sent_at).to be_within(5.seconds).of(Time.current)
    expect(AnnouncementDeliveryJob).to have_been_enqueued.with(announcement.id)
    expect(response).to redirect_to("/admin/avisos")
    expect(flash[:notice]).to include("Aviso enviado para 1 conta")
  end

  it "promoção conta só quem autorizou novidades e promoções" do
    create(:user, onboarding_completed: true).record_consent!("marketing", granted: true, version: nil)
    create(:user, onboarding_completed: true)

    post "/admin/avisos", params: { announcement: params[:announcement].merge(category: "promotional") }

    expect(Announcement.last).to have_attributes(category: "promotional", recipients_count: 1)
  end

  it "sem título ou mensagem não envia e mostra o erro com os campos preenchidos" do
    post "/admin/avisos", params: { announcement: params[:announcement].merge(title: " ") }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(Announcement.count).to eq(0)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("#announcement_body").text).to include("Segure o microfone")
    expect(response.body).to include("Título")
  end

  it "link precisa ser do site (/...) ou https" do
    post "/admin/avisos", params: { announcement: params[:announcement].merge(link_url: "javascript:alert(1)") }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(Announcement.count).to eq(0)
  end

  it "Enviar teste para mim: só para o admin (folha no app dele), nada gravado, campos continuam" do
    allow(NotificationChannel).to receive(:broadcast_to)

    post "/admin/avisos/test", params: params

    expect(response).to have_http_status(:ok)
    expect(Announcement.count).to eq(0)
    expect(AnnouncementDeliveryJob).not_to have_been_enqueued
    expect(NotificationChannel).to have_received(:broadcast_to)
      .with(admin, hash_including(kind: "announcement", id: nil, title: "Chegou o áudio no chat 🎙️"))
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("#announcement_title")["value"]).to eq("Chegou o áudio no chat 🎙️")
    expect(response.body).to include("Nada foi enviado para as outras contas")
  end

  it "histórico: entregues, falhas, quantos viram e a situação" do
    announcement = Announcement.create!(title: "Nova versão", body: "Corrigimos bugs.", status: "sent", sent_by: admin,
                                        sent_at: 1.hour.ago, recipients_count: 120, push_recipients_count: 80,
                                        push_delivered_count: 75, push_failed_count: 5)
    AnnouncementView.create!(announcement: announcement, user: admin)

    get "/admin/avisos"

    row = Nokogiri::HTML(response.body).at_css("#announcement_#{announcement.id}")
    expect(row.text.squish).to include("Nova versão", "120", "75 entregues", "5 falharam", "de 80 contas com aparelho", "Enviado")
    expect(row.css("td")[4].text.squish).to eq("1")
  end
end
