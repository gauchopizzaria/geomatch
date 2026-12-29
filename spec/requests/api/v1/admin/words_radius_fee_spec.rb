require "rails_helper"

# Etapa 3 do documento "GeoMatch painel do ADM 2": palavras iguais às do app (item 3),
# raio do mapa travado em 300 m (item 5) e taxa dos mimos lida das configurações (item 7).
RSpec.describe "Admin · palavras, raio de 300 m e taxa", type: :request do
  let!(:free_plan) { create(:plan, :free) }
  let(:admin) { create(:user, admin: true, plan: free_plan) }
  let(:headers) { { "Authorization" => "Bearer #{JwtService.encode({ sub: admin.id, scope: "admin", mfa: true })}", "Accept" => "application/json" } }

  def json_send(method, path, body = {})
    send(method, "/api/v1/admin/#{path}", params: body.to_json, headers: headers.merge("Content-Type" => "application/json"))
    response.parsed_body
  end

  describe "item 5: raio do mapa" do
    it "aceita até 300 m e recusa mais que isso, explicando o limite" do
      json_send(:patch, "app_settings", settings: { map_radius_m: 300 })
      expect(response).to have_http_status(:ok)
      expect(AppConfig.app(:map_radius_m)).to eq(300)

      body = json_send(:patch, "app_settings", settings: { map_radius_m: 1000 })
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body.to_s).to include("300 metros", "Política de Privacidade")
      expect(AppConfig.app(:map_radius_m)).to eq(300)
    end

    it "um raio maior gravado antes da trava também para em 300 m no app" do
      AppConfig.update_app_settings!("map_radius_m" => 5000)
      expect(AppConfig.map_radius_m).to eq(300)

      AppConfig.update_app_settings!("map_radius_m" => 120)
      expect(AppConfig.map_radius_m).to eq(120)
    end
  end

  describe "item 7: taxa dos mimos" do
    it "a receita e as regras dos mimos mostram a taxa das configurações (12% = 7,01% + 4,99%)" do
      get "/api/v1/admin/revenue", headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["mimo_fees"]).to eq("total_pct" => 12.0, "platform_fee_pct" => 7.01, "gateway_fee_pct" => 4.99)

      get "/api/v1/admin/mimos/catalog", headers: headers
      expect(response.parsed_body["settings"]).to include("platform_fee_pct" => 7.01, "gateway_fee_pct" => 4.99, "total_pct" => 12.0)
    end

    it "se a taxa mudar, o texto muda junto" do
      AppConfig.update_mimo_settings!("service_fee_bp" => 1500, "gateway_fee_bp" => 499)

      get "/api/v1/admin/revenue", headers: headers
      expect(response.parsed_body["mimo_fees"]).to include("total_pct" => 15.0, "platform_fee_pct" => 10.01)
    end
  end

  describe "item 3: palavras do app" do
    it "o funil fala em conexão, não em match" do
      get "/api/v1/admin/funnel", headers: headers
      expect(response).to have_http_status(:ok)
      labels = response.parsed_body["steps"].map { |s| s["label"] }
      expect(labels).to include("Teve a 1ª conexão")
      expect(labels.join(" ")).not_to match(/match/i)
    end

    it "a Central não fala mais em curtida nem match, e o Blog saiu do menu" do
      html = Rails.root.join("public/admin/index.html").read
      # textos com espaço (rótulos), não chaves — entre aspas simples e entre crases
      visible = (html.scan(/'([^'\n]*)'/) + html.scan(/`([^`]*)`/)).flatten.grep(/\s/).reject { |t| t.include?(".match(") }
      expect(visible.grep(/\bcurtid|\bcurtiu\b|\bMatch(es)?\b|\bmatch\b/)).to be_empty
      expect(html).not_to include("/admin/blog_posts")
    end
  end
end
