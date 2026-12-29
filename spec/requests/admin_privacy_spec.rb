require "rails_helper"

# Passo 9 das correções LGPD: sem análise do texto das conversas, sem opinião política,
# BI só com grupos de 50+ pessoas e mapa ao vivo com posição aproximada por padrão.
RSpec.describe "Painel admin: privacidade", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:admin) { create(:user, admin: true, plan: free_plan) }
  let(:headers) { { "Authorization" => "Bearer #{JwtService.encode({ sub: admin.id, scope: "admin", mfa: true })}", "Accept" => "application/json" } }

  describe "nuvem de palavras das conversas" do
    it "a rota não existe mais e os analisadores foram removidos" do
      get "/api/v1/admin/word_cloud", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(defined?(MessageAnalyzer)).to be_nil
      expect(defined?(SentimentAnalyzer)).to be_nil
    end

    it "a Central gerada não chama mais a rota" do
      expect(File.read(Rails.root.join("public/admin/index.html"))).not_to include("word_cloud")
    end
  end

  describe "PATCH /api/v1/profile/survey" do
    let(:user) { create(:user, plan: free_plan) }
    let(:user_headers) { { "Authorization" => "Bearer #{JwtService.encode({ sub: user.id })}", "Accept" => "application/json" } }

    it "ignora political_interests e não devolve o campo" do
      patch "/api/v1/profile/survey", params: { profile: { occupation: "Designer", political_interests: [ "x" ] } },
                                      headers: user_headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).not_to have_key("political_interests")
      expect(user.reload.political_interests).to eq([])
      expect(user.occupation).to eq("Designer")
    end
  end

  describe "GET /api/v1/admin/bi_export" do
    def csv_rows
      get "/api/v1/admin/bi_export", headers: headers
      response.body.delete_prefix("\xEF\xBB\xBF").lines.drop(1)
    end

    it "não exporta grupo com menos de 50 pessoas" do
      create_list(:user, 3, plan: free_plan, birthdate: Date.new(1995, 1, 1), gender: "Mulher")

      expect(csv_rows).to be_empty
    end

    it "exporta o grupo a partir de 50 pessoas" do
      create_list(:user, 50, plan: free_plan, birthdate: Date.new(1995, 1, 1), gender: "Mulher", legal_consents: false)

      rows = csv_rows
      expect(rows.size).to eq(1)
      expect(rows.first).to include("\"Mulher\"").and include(",50,")
    end
  end

  describe "GET /api/v1/admin/live_map" do
    # No mapa agora (User.on_map_now): localização ligada e posição dos últimos 5 minutos
    let!(:person) do
      create(:user, plan: free_plan, latitude: -14.787612, longitude: -39.278145, share_location: true).tap do |u|
        u.update_columns(last_location_updated_at: 1.minute.ago)
      end
    end

    it "por padrão devolve a posição aproximada" do
      get "/api/v1/admin/live_map", headers: headers

      body = response.parsed_body
      item = body["users"].find { |u| u["id"] == person.id }
      expect(body["precision"]).to eq("approximate")
      expect([ item["lat"], item["lng"] ]).to eq(person.approximate_coordinates)
      expect(item["lat"]).not_to eq(-14.787612)
    end

    it "a exata exige motivo e fica registrada em admin_logs" do
      get "/api/v1/admin/live_map", params: { exact: "1" }, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)

      get "/api/v1/admin/live_map", params: { exact: "1", reason: "Denúncia de perseguição #123" }, headers: headers

      item = response.parsed_body["users"].find { |u| u["id"] == person.id }
      expect(item["lat"].to_f).to eq(-14.787612)
      log = AdminLog.find_by(action: "live_map_exact")
      expect(log).to have_attributes(admin_id: admin.id)
      expect(log.details["reason"]).to eq("Denúncia de perseguição #123")
    end
  end
end
