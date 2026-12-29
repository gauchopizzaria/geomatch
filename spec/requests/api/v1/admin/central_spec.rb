require "rails_helper"

# Rotas da nova Central de administração (public/admin/index.html, fonte em admin_central/).
# Toda rota de leitura precisa responder com dados reais — sem ela, a Central mostraria
# dados inventados com o selo "Prévia".
RSpec.describe "Admin · Central (API)", type: :request do
  let!(:free_plan) { create(:plan, :free, features: { "likes_right_limit" => 47 }) }
  let(:gold) { create(:plan, code: "gold", name: "Gold", price_cents: 4799, features: { "allow_invisible" => true, "unlimited_messages" => true }) }
  let(:admin) { create(:user, admin: true, plan: free_plan) }
  let(:headers) { { "Authorization" => "Bearer #{JwtService.encode({ sub: admin.id, scope: "admin", mfa: true })}", "Accept" => "application/json" } }

  # cidade/estado via update_columns: no create o Geocoder tentaria consultar a internet
  def person(city: nil, state: nil, **attrs)
    create(:user, plan: free_plan, **attrs).tap { |user| user.update_columns(city: city, state: state) if city }
  end

  def json_get(path, params = {})
    get "/api/v1/admin/#{path}", params: params, headers: headers
    expect(response).to have_http_status(:ok), "#{path}: #{response.status} #{response.body.first(300)}"
    response.parsed_body
  end

  def json_send(method, path, body = {})
    send(method, "/api/v1/admin/#{path}", params: body.to_json, headers: headers.merge("Content-Type" => "application/json"))
    response.parsed_body
  end

  before do
    allow(ActionCable.server).to receive(:broadcast)
    allow(MimoNotificationService).to receive(:call)
    allow(MimoChatService).to receive(:post_gift)
  end

  it "quem não é admin não entra" do
    other = create(:user, plan: free_plan)
    get "/api/v1/admin/revenue", headers: { "Authorization" => "Bearer #{JwtService.encode({ sub: other.id })}" }
    expect(response).to have_http_status(:forbidden)
  end

  describe "todas as telas respondem (nenhuma cai na prévia)" do
    %w[stats activity funnel feature_adoption cities revenue market_report app_settings team
       mimos/catalog mimos/analytics mimos/transactions wallet/summary wallet/ledger payouts
       stories safety prompts broadcasts broadcasts/estimate users plans logs reports moderation performance].each do |path|
      it "GET #{path}" do
        person(city: "Salvador", state: "BA")
        json_get(path)
      end
    end

    it "a rota de Inteligência Política foi removida (LGPD, art. 11)" do
      get "/api/v1/admin/political_intelligence", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end

  it "stats: campos novos e contadores do menu" do
    user = create(:user, plan: free_plan, verified: true)
    user.create_wallet!(balance_cents: 50_000)
    WithdrawalRequest.create!(user: user, amount_cents: 30_000, pix_key: "52998224725", pix_key_type: "cpf")

    body = json_get("stats")
    expect(body["users"].keys).to include("dau", "mau", "verified")
    expect(body["engagement"].keys).to include("matches_7d", "real_connections_7d", "real_connections_prev_7d")
    expect(body["moderation"].keys).to include("pending_kyc", "reported_stories")
    expect(body["wallet"]["pending_payouts"]).to eq(1)
  end

  it "conexão real = match com 5+ mensagens de cada lado" do
    a = create(:user, plan: free_plan)
    b = create(:user, plan: free_plan)
    real = Match.create!(user: a, matched_user: b)
    5.times { Message.create!(match: real, sender: a, content: "oi") }
    5.times { Message.create!(match: real, sender: b, content: "oi") }
    c = create(:user, plan: free_plan)
    weak = Match.create!(user: a, matched_user: c)
    9.times { Message.create!(match: weak, sender: a, content: "oi") }

    expect(AdminMetrics.real_connections(1.day.ago..1.minute.from_now)).to eq(1)
  end

  describe "usuários" do
    it "lista com gênero/idade/online e filtro por gênero; ficha completa" do
      maria = create(:user, username: "Maria Clara", gender: "Mulher", birthdate: 25.years.ago, plan: free_plan, last_seen_at: 1.minute.ago)
      create(:user, gender: "Homem", plan: free_plan)

      list = json_get("users", gender: "female")
      expect(list["users"].map { |u| u["id"] }).to eq([ maria.id ])
      expect(list["users"].first).to include("gender" => "female", "age" => 25, "is_online" => true)

      detail = json_get("users/#{maria.id}")
      expect(detail).to include("name" => "Maria Clara", "matches_count" => 0, "wallet_cents" => 0)
      expect(detail["timeline"].first["text"]).to eq("Criou a conta")
    end
  end

  describe "planos" do
    it "traduz os recursos da Central para as chaves do app e não apaga as que o app usa" do
      body = json_send(:patch, "plans/#{free_plan.id}", plan: { name: "Free", features: { unlimited_map: false, see_who_liked: true, explore_cities: true }, has_incognito: false })
      expect(response).to have_http_status(:ok)

      flags = free_plan.reload.features
      expect(flags).to include("likes_right_limit" => 47, "see_who_liked_me" => true, "search_by_distance" => true)
      # ois, mensagens e modo oculto agora mudam só pela tela "Free, Plus e Gold" (item 14)
      expect(flags).not_to have_key("likes_right_unlimited")
      expect(flags).not_to have_key("allow_invisible")
      expect(body.dig("plan", "features")).to include("see_who_liked" => true, "explore_cities" => true)
      expect(AdminLog.last.action).to eq("plan_updated")
    end
  end

  describe "mimos" do
    let!(:rosa) do
      MimoItem.create!(name: "Rosa", icon: "🌹", category: "rapidos", position: 1, price_cents: 290, receiver_value_cents: 255,
                       tiers: [ { "key" => "simples", "label" => "rosa", "price_cents" => 290 },
                                { "key" => "especial", "label" => "rosa vermelha", "price_cents" => 490 },
                                { "key" => "premium", "label" => "buquê", "price_cents" => 990 } ])
    end

    it "catálogo com categorias numeradas, níveis e regras (taxas de hoje: 7,01% + 4,99%)" do
      body = json_get("mimos/catalog")
      rapidos = body["categories"].find { |c| c["key"] == "rapidos" }
      expect(rapidos).to include("id" => 1, "name" => "Mimos rápidos", "icon" => "🌹")
      expect(rapidos["items"].first["tiers"].map { |t| t["price_cents"] }).to eq([ 290, 490, 990 ])
      expect(body["settings"]).to include("platform_fee_pct" => 7.01, "gateway_fee_pct" => 4.99, "min_withdrawal_cents" => 30_000)
    end

    it "editar preço, desligar, criar e excluir mimo vale no app na hora" do
      json_send(:patch, "mimos/items/#{rosa.id}", item: { active: false })
      expect(rosa.reload.active).to be(false)

      json_send(:patch, "mimos/items/#{rosa.id}", item: { tiers: [ { key: "simples", label: "rosa", price_cents: 390 }, { key: "especial", label: "rosa vermelha", price_cents: 590 }, { key: "premium", label: "buquê", price_cents: 1290 } ] })
      expect(rosa.reload.tier("simples")[:price_cents]).to eq(390)
      expect(rosa.price_cents).to eq(390)

      bad = json_send(:patch, "mimos/items/#{rosa.id}", item: { tiers: [ { key: "simples", label: "a", price_cents: 900 }, { key: "especial", label: "b", price_cents: 500 }, { key: "premium", label: "c", price_cents: 1000 } ] })
      expect(response).to have_http_status(:unprocessable_entity)
      expect(bad["error"]).to include("Simples < Especial < Premium")

      created = json_send(:post, "mimos/items", item: { name: "Café", icon: "☕", category_id: 2, active: true, featured: true,
                                                        tiers: [ { key: "simples", label: "espresso", price_cents: 790 }, { key: "especial", label: "cappuccino", price_cents: 1490 }, { key: "premium", label: "especial", price_cents: 2490 } ] })
      expect(response).to have_http_status(:created)
      cafe = MimoItem.find(created.dig("item", "id"))
      expect(cafe).to have_attributes(category: "bebidas", featured: true)

      json_send(:delete, "mimos/items/#{cafe.id}")
      expect(cafe.reload.archived_at).to be_present
      expect(MimoItem.catalog.flat_map { |c| c[:items] }).not_to include(cafe)
    end

    it "categorias: renomear, desligar, criar e reordenar refletem no catálogo do app" do
      json_send(:patch, "mimos/categories/1", category: { name: "Rápidos e fofos", icon: "💖" })
      expect(MimoItem.categories.first).to include(key: "rapidos", title: "Rápidos e fofos", icon: "💖")

      json_send(:post, "mimos/categories", category: { name: "Pets", icon: "🐶", active: true })
      expect(response).to have_http_status(:created)
      expect(MimoItem.category_keys).to include("pets")

      json_send(:patch, "mimos/categories/1", category: { active: false })
      expect(MimoItem.categories.map { |c| c[:key] }).not_to include("rapidos")
      expect(MimoItem.catalog.map { |c| c[:key] }).not_to include("rapidos")

      json_send(:patch, "mimos/reorder", categories: [ 2, 3 ])
      expect(MimoItem.categories.first(2).map { |c| c[:key] }).to eq(%w[bebidas comidas])
    end

    it "regras: o saque mínimo muda sozinho (tela de saques) e tem teto" do
      json_send(:patch, "mimos/settings", settings: { min_withdrawal_cents: 500 })
      expect(response).to have_http_status(:ok)
      expect(WithdrawalService.minimum_amount_cents).to eq(500)

      json_send(:patch, "mimos/settings", settings: { min_withdrawal_cents: 2_000_000 })
      expect(response).to have_http_status(:unprocessable_content).or have_http_status(:unprocessable_entity)
      expect(WithdrawalService.minimum_amount_cents).to eq(500)
    end

    it "regras: taxas e limites salvos passam a valer no cálculo e nos serviços" do
      json_send(:patch, "mimos/settings", settings: { platform_fee_pct: 8, gateway_fee_pct: 4, min_withdrawal_cents: 2000, custom_min_cents: 1000, custom_max_cents: 100_000 })
      expect(response).to have_http_status(:ok)

      expect(MimoFeeCalculator.call(10_000).receiver_value_cents).to eq(8_800)
      expect(MimoFeeCalculator.service_fee_rate).to eq(BigDecimal("0.12"))
      expect(WithdrawalService.minimum_amount_cents).to eq(2000)
      expect(MimoSelection.custom_max_cents).to eq(100_000)

      json_send(:patch, "mimos/settings", settings: { custom_min_cents: 5000, custom_max_cents: 1000 })
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "reajuste em massa mantém Simples < Especial < Premium e arredonda para ,90" do
      body = json_send(:post, "mimos/bulk_price", category_id: 1, percent: 10, round_90: true)
      expect(body["changed"]).to eq(1)
      expect(rosa.reload.tier_list.map { |t| t[:price_cents] }).to eq([ 290, 490, 1090 ])
    end

    it "estorno de mimo pago com saldo: volta para o saldo de quem enviou e sai do de quem recebeu" do
      sender = person
      receiver = person
      mimo = MimoTransaction.create!(sender: sender, receiver: receiver, mimo_item: rosa, price_cents: 1000,
                                     receiver_value_cents: 880, platform_fee_cents: 120, status: "completed")
      receiver.create_wallet!(balance_cents: 880, lifetime_earned_cents: 880)

      list = json_get("mimos/transactions")
      expect(list["transactions"].first).to include("status" => "delivered", "method" => "wallet", "amount_cents" => 1000)

      body = json_send(:post, "mimos/transactions/#{mimo.id}/refund", reason: "Fraude ou golpe")
      expect(response).to have_http_status(:ok)
      expect(body.dig("transaction", "status")).to eq("refunded")
      expect(receiver.wallet.reload.balance_cents).to eq(0)
      expect(sender.wallet.reload.balance_cents).to eq(1000)
      expect(AdminLog.last).to have_attributes(action: "refund", target_id: 0)

      again = json_send(:post, "mimos/transactions/#{mimo.id}/refund", reason: "x")
      expect(response).to have_http_status(:unprocessable_entity)
      expect(again["error"]).to include("completed")
    end

    it "estorno quando quem recebeu já sacou: debita o que dá e a diferença vira pendência de conciliação" do
      sender = person
      receiver = person
      receiver.create_wallet!(balance_cents: 300)
      mimo = MimoTransaction.create!(sender: sender, receiver: receiver, mimo_item: rosa, price_cents: 1000,
                                     receiver_value_cents: 880, platform_fee_cents: 120, status: "completed")

      json_send(:post, "mimos/transactions/#{mimo.id}/refund", reason: "Pedido de quem enviou")
      expect(response).to have_http_status(:ok)
      expect(receiver.wallet.reload.balance_cents).to eq(0)
      expect(WalletReconciliation.last.expected_balance_cents - WalletReconciliation.last.actual_balance_cents).to eq(580)
    end

    it "números: GMV, ticket, método e categoria só com pagamento confirmado" do
      sender = person(city: "Salvador", state: "BA", gender: "Homem")
      receiver = create(:user, plan: free_plan, gender: "Mulher")
      MimoTransaction.create!(sender: sender, receiver: receiver, mimo_item: rosa, tier: "especial", price_cents: 490, receiver_value_cents: 431, platform_fee_cents: 59, status: "completed")
      MimoTransaction.create!(sender: sender, receiver: receiver, mimo_item: rosa, price_cents: 990, receiver_value_cents: 871, status: "pending")

      body = json_get("mimos/analytics", days: 30)
      expect(body["kpis"]).to include("count" => 1, "gmv_cents" => 490, "platform_revenue_cents" => 59)
      expect(body["by_method"]).to eq("wallet" => 100)
      expect(body["by_category"].first).to include("key" => "rapidos", "count" => 1)
      expect(body["flows"]).to eq([ { "from" => "male", "to" => "female", "pct" => 100 } ])
      expect(body["by_hour"].size).to eq(24)
    end
  end

  describe "carteira e saques" do
    let(:maria) { create(:user, username: "Maria", plan: free_plan, created_at: 2.days.ago) }
    let!(:request_row) do
      maria.create_wallet!(balance_cents: 40_000, payout_holder_name: "Titular Teste", payout_holder_cpf: "52998224725")
      WithdrawalService.request!(user: maria, amount_cents: 30_000, pix_key: "529.982.247-25", pix_key_type: "cpf")
    end

    before { allow(MpTransferService).to receive(:call) }

    it "fila com risco e chave mascarada; aprovar, marcar como pago e recusar usam o fluxo de sempre" do
      body = json_get("payouts", status: "pending")
      row = body["payouts"].first
      expect(row).to include("status" => "pending", "amount_cents" => 30_000, "pix_key_masked" => "***.982.247-**")
      expect(row["risk"]["flags"].map { |f| f["key"] }).to include("new_account", "no_kyc")
      expect(body["mode"]).to eq("manual")

      json_send(:patch, "payouts/#{request_row.id}/approve")
      expect(request_row.reload.status).to eq("approved")
      json_send(:patch, "payouts/#{request_row.id}/mark_paid")
      expect(request_row.reload.status).to eq("paid")
      expect(AdminLog.pluck(:action)).to include("payout_approved", "payout_paid")

      summary = json_get("wallet/summary")
      expect(summary["withdrawals_30d_cents"]).to eq(30_000)
      expect(json_get("wallet/ledger")["entries"].first).to include("type" => "withdrawal", "amount_cents" => -30_000)
    end

    it "com o Banco Inter: informa o provedor, o saldo e bloqueia a baixa manual de Pix em andamento" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("PIX_PAYOUT_PROVIDER").and_return("inter")
      allow_any_instance_of(PixPayout::InterAdapter).to receive(:enabled?).and_return(true)
      allow_any_instance_of(PixPayout::InterAdapter).to receive(:balance_cents).and_return(50_000)
      request_row.update!(status: "approved", payout_provider: "inter", payout_external_id: "c1", payout_status: "pending")

      body = json_get("payouts")
      expect(body["mode"]).to eq("automatic")
      expect(body["provider"]).to include("key" => "inter", "label" => "Banco Inter",
                                          "balance_cents" => 50_000, "approved_total_cents" => 30_000,
                                          "min_withdrawal_cents" => 30_000)
      expect(body["payouts"].first).to include("payout_in_flight" => true)

      patch "/api/v1/admin/payouts/#{request_row.id}/mark_paid", headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["error"]).to include("Banco Inter")
      expect(request_row.reload.status).to eq("approved")
    end

    it "recusar devolve para a carteira e guarda o motivo" do
      json_send(:patch, "payouts/#{request_row.id}/reject", reason: "Suspeita de fraude")
      expect(request_row.reload).to have_attributes(status: "rejected", admin_notes: "Suspeita de fraude")
      expect(maria.wallet.reload.pending_withdrawal_cents).to eq(0)
    end

    it "devolver para a carteira: aprovado com envio que falhou volta para o saldo; mostra o titular" do
      WithdrawalService.approve!(request_row, admin: admin)
      request_row.update!(payout_status: "failed")

      row = json_get("payouts")["payouts"].first
      expect(row).to include("holder_name" => "Titular Teste", "holder_cpf_masked" => "•••.982.247-••")

      json_send(:patch, "payouts/#{request_row.id}/return_to_wallet", reason: "Chave Pix inválida")
      expect(response).to have_http_status(:ok)
      expect(request_row.reload).to have_attributes(status: "rejected", payout_status: "returned", admin_notes: "Chave Pix inválida")
      expect(maria.wallet.reload).to have_attributes(balance_cents: 40_000, pending_withdrawal_cents: 0)

      json_send(:patch, "payouts/#{request_row.id}/return_to_wallet", reason: "de novo")
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "comunicação (push por segmento)" do
    it "estima o alcance e envia só para o segmento; agendado espera a hora" do
      # Promoção (o padrão): só quem autorizou novidades e promoções
      person(city: "Salvador").tap { |u| u.update_columns(fcm_token: "a") }.record_consent!("marketing", granted: true, version: nil)
      person(city: "Recife").tap { |u| u.update_columns(fcm_token: "b") }.record_consent!("marketing", granted: true, version: nil)
      person(city: "Salvador").update_columns(fcm_token: "c") # não autorizou
      expect(json_get("broadcasts/estimate", city: "Salvador", category: "service")["reach"]).to eq(2)

      expect(json_get("broadcasts/estimate", city: "Salvador")["reach"]).to eq(1)

      body = json_send(:post, "broadcasts", broadcast: { title: "Sextou", body: "Tem gente perto", deeplink: "/discover_3d", segment: { city: "Salvador" } })
      expect(response).to have_http_status(:created)
      announcement = Announcement.find(body.dig("broadcast", "id"))
      expect(announcement).to have_attributes(show_in_app: false, send_push: true, link_url: "/discover_3d", segment: { "city" => "Salvador" })
      expect(announcement.push_audience_scope.count).to eq(1)

      later = json_send(:post, "broadcasts", broadcast: { title: "Amanhã", body: "Show", scheduled_at: 1.day.from_now.iso8601 })
      expect(later.dig("broadcast", "status")).to eq("scheduled")
      expect(Announcement.find(later.dig("broadcast", "id")).status).to eq("scheduled")
    end
  end

  describe "configurações do app" do
    it "salva e aplica: curtidas do Free no plano, mensagens, fotos e manutenção" do
      body = json_get("app_settings")
      expect(body["settings"]).to include("free_likes_per_day" => 47, "free_messages_per_day" => 3, "map_radius_m" => 300)

      json_send(:patch, "app_settings", settings: { free_likes_per_day: 30, free_messages_per_day: 5, max_photos: 4, maintenance_mode: false })
      expect(response).to have_http_status(:ok)
      expect(free_plan.reload.features["likes_right_limit"]).to eq(30)
      expect(AppConfig.app(:free_messages_per_day)).to eq(5)
      expect(User.album_photos_limit).to eq(3)

      json_send(:patch, "app_settings", settings: { map_radius_m: 10 })
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "perguntas do perfil" do
    it "lista as fixas, edita, desliga e cria — e o Editar perfil segue a Central" do
      list = json_get("prompts")["prompts"]
      expect(list.size).to eq(ProfilePrompt::QUESTIONS.size)

      json_send(:patch, "prompts/hot_take", prompt: { active: false })
      user = create(:user, plan: free_plan)
      expect(ProfilePrompt.options_for(user).map(&:last)).not_to include("hot_take")

      created = json_send(:post, "prompts", prompt: { text: "Meu acarajé favorito é…", category: "Cidade", gold_only: false })
      key = created.dig("prompt", "key")
      expect(ProfilePrompt.options_for(user).map(&:last)).to include(key)
      expect(ProfilePrompt.question_text(key)).to eq("Meu acarajé favorito é…")
    end
  end

  describe "equipe" do
    it "lista admins e dá acesso a uma conta que já existe" do
      colleague = create(:user, email: "ana@geomatch.test", plan: free_plan)
      json_send(:post, "team", member: { email: "ANA@geomatch.test", role: "support" })
      expect(response).to have_http_status(:created)
      expect(colleague.reload.admin?).to be(true)

      json_send(:post, "team", member: { email: "ninguem@x.com" })
      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_get("team")["team"].size).to eq(2)
    end
  end

  describe "segurança e stories" do
    it "conta o uso da Central de Segurança e permite marcar o pânico como acompanhado" do
      user = person(city: "Salvador")
      event = SafetyEvent.create!(user: user, kind: "panic", had_location: true, city: "Salvador")
      SafetyEvent.create!(user: user, kind: "share_location", had_location: true)

      body = json_get("safety")
      expect(body["kpis"]).to include("panic_alerts_30d" => 1, "location_shares_30d" => 1)
      expect(body["recent_panic"].first).to include("id" => event.id, "followed_up" => false)

      json_send(:patch, "safety/panic/#{event.id}/follow_up")
      expect(event.reload.followed_up_at).to be_present
    end
  end

  describe "mercado (k-anonimato)" do
    it "cidade com menos de 50 pessoas não gera relatório" do
      person(city: "Itabuna")
      body = json_get("market_report", city: "Itabuna")
      expect(body).to include("insufficient" => true, "min_group_size" => 50)
      expect(body).not_to have_key("age")
    end
  end
end
