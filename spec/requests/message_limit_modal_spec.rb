require "rails_helper"

# Aviso "Suas mensagens no mapa acabaram hoje" (shared/_message_limit_modal), mostrado
# pelo POST /start_chat/:user_id quando o Free passou do limite diário de conversas.
RSpec.describe "Aviso de limite de mensagens (Free)", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  let(:free_plan) { Plan.find_by(code: "free") || create(:plan, :free) }
  let(:me) do
    create(:user, plan: free_plan, onboarding_completed: true, latitude: -12.9714, longitude: -38.5014,
                  messages_count: 3, last_message_reset_at: Time.zone.parse("2026-12-27 14:32"))
  end
  let(:felipe) { create(:user, username: "Felipe", onboarding_completed: true, latitude: -12.9705, longitude: -38.5014) }

  around { |example| travel_to(Time.zone.parse("2026-12-27 18:00")) { example.run } }

  before do
    allow(AppConfig).to receive(:app).and_call_original
    allow(AppConfig).to receive(:app).with(:free_messages_per_day).and_return(3)
    sign_in me, scope: :user
  end

  def post_start_chat
    post "/start_chat/#{felipe.id}", headers: { "Accept" => "text/vnd.turbo-stream.html" }
    Nokogiri::HTML(response.body)
  end

  it "mostra o aviso novo no #upgrade-modal-container, com o uso do dia, o Plus e o envio avulso" do
    create(:plan, code: "plus", name: "Plus", price_cents: 2290, duration_months: 1)

    expect { post_start_chat }.not_to change(Match, :count)

    expect(response.media_type).to eq("text/vnd.turbo-stream.html")
    expect(response.body).to include('target="upgrade-modal-container"')
    page = Nokogiri::HTML(response.body)
    modal = page.at_css(".mlm-card")

    expect(modal.at_css(".mlm-title").text.squish).to eq("Suas mensagens no mapa acabaram hoje")
    expect(modal.at_css(".mlm-title span").text).to eq("acabaram hoje")
    expect(modal.at_css(".mlm-text").text.squish).to eq(
      "No plano Free você pode mandar 3 mensagens por dia para quem encontra no mapa. " \
      "Libere mensagens ilimitadas ou envie só esta agora."
    )
    expect(modal.css(".mlm-bar").size).to eq(3)
    expect(modal.css(".mlm-bar.is-used").size).to eq(3)
    expect(modal.at_css(".mlm-usage__count").text.squish).to eq("3 de 3 usadas")
    # Zera 24h depois da 1ª mensagem do ciclo (14h32 de hoje -> amanhã às 14h32)
    expect(modal.at_css(".mlm-usage__renew").text.squish).to eq("Renova amanhã às 14h32")
    expect(modal.at_css(".mlm-offer__text strong").text).to eq("Mensagens ilimitadas")
    expect(modal.at_css(".mlm-offer__text small").text.squish).to eq("No mapa, a partir do Plus · R$ 22,90/mês")
    expect(modal.at_css("a.mlm-cta").text.squish).to eq("Ver planos")
    expect(modal.at_css("a.mlm-cta")["href"]).to eq("/plans")

    oneoff = modal.at_css("form.mlm-oneoff-form")
    expect(oneoff["action"]).to eq("/checkout/one_off_message")
    expect(oneoff.at_css(".mlm-oneoff").text.squish).to eq("Enviar só esta por #{Setting.one_off_message_price_formatted}")
    expect(modal.at_css(".mlm-later").text.squish).to eq("Agora não")
    expect(modal.at_css(".mlm-close")["aria-label"]).to eq("Fechar")

    # O aviso antigo saiu
    expect(response.body).not_to include("Limite de Conversas")
  end

  it "sem plano Plus no banco, o card não inventa preço" do
    Plan.where(code: "plus").delete_all
    modal = post_start_chat.at_css(".mlm-card")

    expect(modal.at_css(".mlm-offer__text small").text.squish).to eq("No mapa, a partir do Plus")
  end

  it "quem ainda tem mensagens no dia abre a conversa normalmente (sem aviso)" do
    me.update_columns(messages_count: 1)

    expect { post_start_chat }.to change(Match, :count).by(1)
    expect(response.body).not_to include("mlm-card")
  end
end
