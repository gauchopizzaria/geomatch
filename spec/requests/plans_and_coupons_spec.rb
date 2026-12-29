require "rails_helper"

# Itens 14 ("Free, Plus e Gold") e 15 ("Cupons e parcerias") do painel do ADM 2.
RSpec.describe "Planos e cupons (ADM 2, itens 14 e 15)", type: :request do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let!(:free_plan) { create(:plan, :free) }
  let!(:plus) do
    create(:plan, code: "plus", name: "Plus", price_cents: 2290,
                  features: { "see_who_liked_me" => true, "unlimited_messages" => true })
  end
  let!(:gold) do
    create(:plan, code: "gold", name: "Gold", price_cents: 5490,
                  features: { "see_who_liked_me" => true, "unlimited_messages" => true,
                              "allow_invisible" => true, "rewind_profile" => true })
  end
  let!(:owner) { create(:user, admin: true, admin_role: "owner", onboarding_completed: true) }
  let(:headers) { { "Authorization" => "Bearer #{JwtService.encode(sub: owner.id, scope: 'admin', mfa: true)}" } }

  def patch_tier(plan, tier)
    patch "/api/v1/admin/tiers/#{plan.id}", params: { tier: tier }, headers: headers, as: :json
  end

  describe "tela Free, Plus e Gold" do
    it "lista os três planos com ois, mensagens e recursos" do
      get "/api/v1/admin/tiers", headers: headers
      expect(response).to have_http_status(:ok)
      tiers = response.parsed_body["tiers"].index_by { |t| t["code"] }
      expect(tiers.keys).to eq(%w[free plus gold])
      expect(tiers["free"]["likes_limit"]).to eq(47)
      expect(tiers["gold"]["messages_limit"]).to be_nil
      expect(tiers["gold"]["features"]["invisible_mode"]).to be(true)
    end

    it "a mudança vale no app na hora e Configurações mostra o mesmo número do Free" do
      user = create(:user, plan: free_plan, onboarding_completed: true)
      patch_tier(free_plan, { messages_limit: 5 })
      expect(response).to have_http_status(:ok)

      user.update_columns(messages_count: 4, last_message_reset_at: Time.current)
      expect(user.reload.can_send_message?).to be(true)
      user.update_columns(messages_count: 5)
      expect(user.reload.can_send_message?).to be(false)

      get "/api/v1/admin/app_settings", headers: headers
      expect(response.parsed_body.dig("settings", "free_messages_per_day")).to eq(5)
      expect(AdminLog.where(action: "plan_rules_updated").count).to eq(1)
    end

    it "piorar o plano pago fica para a renovação de quem já paga, com aviso" do
      payer = create(:user, plan: plus, premium_until: 20.days.from_now, onboarding_completed: true)
      payment = create(:payment, user: payer, plan: plus)
      payment.update_columns(state: "approved", paid_at: 10.days.ago, created_at: 10.days.ago)

      expect { patch_tier(plus, { messages_limit: 10 }) }.to have_enqueued_job(PlanChangeNoticeJob)
      expect(response.parsed_body["kept_until_renewal"]).to include("messages_limit")

      payer.update_columns(messages_count: 50, last_message_reset_at: Time.current)
      expect(payer.reload.can_send_message?).to be(true) # quem pagou antes segue sem limite até renovar

      newcomer = create(:user, plan: plus, premium_until: 30.days.from_now, onboarding_completed: true)
      newcomer.update_columns(messages_count: 10, last_message_reset_at: Time.current)
      expect(newcomer.reload.can_send_message?).to be(false)
    end

    it "recusa preço abaixo de R$ 1,00 e limite inválido" do
      patch_tier(gold, { price_cents: 50 })
      expect(response).to have_http_status(:unprocessable_entity)
      patch_tier(gold, { likes_limit: -3 })
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "desligar o modo oculto do Plus/Gold muda a permissão" do
      patch_tier(gold, { features: { invisible_mode: false } })
      expect(response).to have_http_status(:ok)
      expect(gold.reload.allows_invisible?).to be(false)
    end
  end

  describe "cupom" do
    let(:user) { create(:user, plan: free_plan, onboarding_completed: true) }

    it "Gold numa conta grátis dá o Gold inteiro e volta ao grátis no fim do prazo" do
      coupon = create(:coupon, plan_codes: [ "gold" ], duration_days: 7)
      result = user.apply_coupon(coupon.code)
      expect(result[:success]).to be(true)

      user.reload
      expect(user.effective_plan).to eq(gold)
      expect(user.can_use_invisible_mode?).to be(true)
      expect(user.can_hide_age?).to be(true)
      user.update_columns(messages_count: 99, last_message_reset_at: Time.current)
      expect(user.can_send_message?).to be(true)
      expect(user.plan).to eq(free_plan) # o plano pago não muda

      travel_to(8.days.from_now) do
        fresh = User.find(user.id)
        expect(fresh.effective_plan).to eq(free_plan)
        expect(fresh.can_use_invisible_mode?).to be(false)
      end
    end

    it "não mexe nos dias pagos de quem já assina" do
      paid_until = 20.days.from_now.change(usec: 0)
      subscriber = create(:user, plan: plus, premium_until: paid_until, onboarding_completed: true)
      coupon = create(:coupon, plan_codes: [ "gold" ], duration_days: 7)
      expect(subscriber.apply_coupon(coupon.code)[:success]).to be(true)

      subscriber.reload
      expect(subscriber.premium_until.to_i).to eq(paid_until.to_i)
      expect(subscriber.effective_plan).to eq(gold)
      travel_to(10.days.from_now) { expect(User.find(subscriber.id).effective_plan).to eq(plus) }
    end

    it "a última vaga vai para uma pessoa só" do
      coupon = create(:coupon, usage_limit: 1)
      other = create(:user, plan: free_plan, onboarding_completed: true)
      expect(user.apply_coupon(coupon.code)[:success]).to be(true)
      second = other.apply_coupon(coupon.code)
      expect(second[:success]).to be(false)
      expect(coupon.reload.used_count).to eq(1)
    end

    it "não deixa usar o mesmo cupom duas vezes" do
      coupon = create(:coupon)
      user.apply_coupon(coupon.code)
      expect(user.apply_coupon(coupon.code)[:message]).to eq("Você já usou este cupom.")
    end

    it "respeita 'só contas novas' e 'para um e-mail'" do
      old_account = create(:user, plan: free_plan, onboarding_completed: true, created_at: 10.days.ago)
      only_new = create(:coupon, new_accounts_only: true)
      expect(old_account.apply_coupon(only_new.code)[:message]).to eq("Este cupom é só para contas novas.")
      expect(user.apply_coupon(only_new.code)[:success]).to be(true)

      targeted = create(:coupon, target_email: "alguem@exemplo.com")
      expect(user.apply_coupon(targeted.code)[:success]).to be(false)
    end

    it "não vale antes da data de início" do
      coupon = create(:coupon, starts_at: 2.days.from_now)
      expect(user.apply_coupon(coupon.code)[:message]).to eq("Este cupom ainda não começou a valer.")
    end
  end

  describe "/cupom/CODIGO" do
    let(:coupon) { create(:coupon, code: "FESTA7") }

    it "guarda o código enquanto a pessoa entra e volta para o cupom" do
      get "/cupom/#{coupon.code}"
      expect(response).to have_http_status(:ok)

      user = create(:user, plan: free_plan, onboarding_completed: true)
      sign_in user, scope: :user
      get "/meu-perfil"
      expect(response).to redirect_to("/cupom/FESTA7")

      post "/cupom/FESTA7/ativar"
      expect(response).to redirect_to("/meu-perfil")
      expect(user.reload.effective_plan).to eq(gold)
    end

    it "no app do iPhone não ativa e esconde o campo do cupom" do
      user = create(:user, plan: free_plan, onboarding_completed: true)
      sign_in user, scope: :user
      ios = { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Turbo Native iOS" }

      post "/cupom/#{coupon.code}/ativar", headers: ios
      expect(user.reload.coupon_plan_id).to be_nil

      get "/meu-perfil", headers: ios
      expect(response.body).not_to include("me-coupon-form")
      get "/meu-perfil"
      expect(response.body).to include("me-coupon-form")
    end
  end

  describe "Cupons e parcerias (admin)" do
    it "cria um cupom com link e QR Code, e pausa em vez de apagar" do
      post "/api/v1/admin/coupons", params: { coupon: { code: "bar10", plan_code: "plus", duration_days: 10, usage_limit: 50, kind: "partnership", partner: "Bar do Zé" } },
                                    headers: headers, as: :json
      expect(response).to have_http_status(:created)
      body = response.parsed_body["coupon"]
      expect(body["code"]).to eq("BAR10")
      expect(body["link"]).to end_with("/cupom/BAR10")

      patch "/api/v1/admin/coupons/#{body['id']}", params: { coupon: { active: false } }, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(Coupon.find(body["id"]).active).to be(false)
      expect(AdminLog.where(action: %w[coupon_created coupon_updated]).count).to eq(2)
    end

    it "gera um lote de códigos únicos e baixa a lista" do
      post "/api/v1/admin/coupons", params: { coupon: { code: "festa", plan_code: "gold", duration_days: 7, batch_count: 5 } }, headers: headers, as: :json
      expect(response).to have_http_status(:created)
      key = response.parsed_body["batch_key"]
      expect(Coupon.where(batch_key: key).pluck(:usage_limit).uniq).to eq([ 1 ])

      get "/api/v1/admin/coupons/batch/#{key}", headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.body.lines.size).to eq(6)
      expect(AdminLog.where(action: "coupon_batch_downloaded").count).to eq(1)
    end

    it "recusa plano que não seja Plus ou Gold" do
      post "/api/v1/admin/coupons", params: { coupon: { code: "X1X", plan_code: "free", duration_days: 7 } }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "quem cuida do site não entra em cupons nem em planos" do
      mod = create(:user, admin: true, admin_role: "content", onboarding_completed: true)
      mod_headers = { "Authorization" => "Bearer #{JwtService.encode(sub: mod.id, scope: 'admin', mfa: true)}" }
      get "/api/v1/admin/coupons", headers: mod_headers
      expect(response).to have_http_status(:forbidden)
      get "/api/v1/admin/tiers", headers: mod_headers
      expect(response).to have_http_status(:forbidden)
    end
  end
end
