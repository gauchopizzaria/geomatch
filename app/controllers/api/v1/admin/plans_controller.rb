# frozen_string_literal: true

module Api
  module V1
    module Admin
      # Controller para gestão de planos de assinatura (SaaS)
      # Herda autenticação JWT e verificação de admin de BaseController
      class PlansController < Api::V1::Admin::BaseController
        # recurso na Central => chave em plans.features que o app consulta
        FEATURE_KEYS = {
          "unlimited_map"      => "likes_right_unlimited",
          "see_who_liked"      => "see_who_liked_me",
          "see_my_likes"       => "see_who_i_liked",
          "unlimited_messages" => "unlimited_messages",
          "hide_age"           => "hide_age",
          "hide_ads"           => "hide_ads",
          "explore_cities"     => "search_by_distance",
          "rewind"             => "rewind_profile"
        }.freeze

        before_action :set_plan, only: [:show, :update, :destroy]

        # GET /api/v1/admin/plans
        # Lista todos os planos (ativos e inativos) para gestão completa
        def index
          ActiveRecord::Base.connection.schema_cache.clear!
          @plans = Plan.order(:price_cents, :name)

          render json: {
            plans: @plans.map { |plan| serialize_plan(plan) },
            meta: {
              total: @plans.count,
              active: @plans.where(active: true).count,
              inactive: @plans.where(active: false).count
            }
          }, status: :ok
        rescue => e
          Rails.logger.error "[PlansController#index] #{e.message}\n#{e.backtrace.first(5).join("\n")}"
          render json: { error: 'Não foi possível carregar os planos agora.' }, status: :internal_server_error
        end

        # GET /api/v1/admin/plans/:id
        # Mostra detalhes de um plano específico
        def show
          render json: {
            plan: serialize_plan(@plan, detailed: true)
          }, status: :ok
        end

        # POST /api/v1/admin/plans
        # Cria um novo plano de assinatura
        def create
          @plan = Plan.new(plan_params.except(:features))
          @plan.features = merged_features({})

          if @plan.save
            audit!('plan_created', @plan, name: @plan.name, price_cents: @plan.price_cents)
            render json: {
              message: 'Plano criado com sucesso.',
              plan: serialize_plan(@plan)
            }, status: :created
          else
            render json: {
              error: 'Erro ao criar plano.',
              details: @plan.errors.full_messages
            }, status: :unprocessable_entity
          end
        rescue StandardError => e
          Rails.logger.error "[PlansController#create] #{e.message}\n#{e.backtrace.first(3).join("\n")}"
          render json: { error: 'Não foi possível criar o plano agora.' }, status: :internal_server_error
        end

        # PATCH/PUT /api/v1/admin/plans/:id
        # Atualiza um plano existente
        def update
          attrs = plan_params.except(:features)
          attrs[:features] = merged_features(@plan.features) if params.dig(:plan, :features)
          old_price = @plan.price_cents
          if @plan.update(attrs)
            audit!('plan_updated', @plan, name: @plan.name, price_from: old_price, price_to: @plan.price_cents)
            alert_price_change!("Plano #{@plan.name}", money_label(old_price), money_label(@plan.price_cents))
            render json: {
              message: 'Plano atualizado com sucesso.',
              plan: serialize_plan(@plan)
            }, status: :ok
          else
            render json: {
              error: 'Erro ao atualizar plano.',
              details: @plan.errors.full_messages
            }, status: :unprocessable_entity
          end
        end

        # DELETE /api/v1/admin/plans/:id
        # Soft delete: desativa o plano em vez de deletar
        # Isso preserva assinaturas antigas que referenciam este plano
        def destroy
          if @plan.update(active: false)
            audit!('plan_deactivated', @plan, name: @plan.name)
            render json: {
              message: 'Plano desativado com sucesso. Assinaturas existentes permanecem válidas.',
              plan: serialize_plan(@plan)
            }, status: :ok
          else
            render json: {
              error: 'Erro ao desativar plano.',
              details: @plan.errors.full_messages
            }, status: :unprocessable_entity
          end
        end

        private

        # features como a Central entende (unlimited_map, see_who_liked…)
        def central_features(plan)
          flags = (plan.features || {}).stringify_keys
          FEATURE_KEYS.to_h do |central, app|
            value = case central
                    when "hide_age" then plan.allows_hide_age?
                    when "hide_ads" then plan.allows_hide_ads?
                    when "unlimited_messages" then plan.messages_limit.nil?
                    when "unlimited_map" then plan.likes_limit.nil?
                    else flags[app] == true
                    end
            [ central, value ]
          end
        end

        # Junta o que veio da Central às features atuais do plano, nas chaves do app.
        # Modo oculto: a coluna has_incognito e a chave allow_invisible andam juntas.
        def merged_features(current)
          flags = (current || {}).stringify_keys
          incoming = params.dig(:plan, :features)
          incoming = incoming.respond_to?(:to_unsafe_h) ? incoming.to_unsafe_h : incoming.to_h
          incoming.each do |key, value|
            app_key = FEATURE_KEYS[key.to_s] || key.to_s
            next if %w[has_incognito has_boost].include?(app_key)
            # Ois, mensagens e modo oculto mudam só pela tela "Free, Plus e Gold" (PlanRules, item 14):
            # aqui eles salvavam sem mudar nada no app
            next if %w[unlimited_messages likes_right_unlimited allow_invisible invisible_mode].include?(app_key)

            flags[app_key] = ActiveModel::Type::Boolean.new.cast(value) == true
          end
          flags
        end

        def set_plan
          @plan = Plan.find(params[:id])
        rescue ActiveRecord::RecordNotFound
          render json: { error: 'Plano não encontrado.' }, status: :not_found
        end

        # Parâmetros permitidos para criação/atualização de planos
        def plan_params
          params.fetch(:plan, params).permit(
            :code,
            :name,
            :description,
            :price_cents,
            :price_currency,
            :duration_days,
            :duration_months,
            :has_boost,
            :active,
            :is_recommended,
            features: {}
          )
        end

        # Serializa um plano para JSON
        # @param detailed [Boolean] Se true, inclui campos extras
        def serialize_plan(plan, detailed: false)
          base = {
            id: plan.id,
            code: plan.code,
            name: plan.name,
            description: plan.description,
            price_cents: plan.price_cents,
            price_currency: plan.price_currency,
            price_formatted: format_price(plan.price_cents, plan.price_currency),
            duration_days: plan.duration_days,
            duration_months: plan.duration_months,
            # Os mesmos números da tela "Free, Plus e Gold" (Plan#likes_limit/#messages_limit)
            max_likes_per_day: plan.likes_limit || 0,
            likes_limit: plan.likes_limit,
            messages_limit: plan.messages_limit,
            has_boost: !!plan['has_boost'],
            has_incognito: plan.allows_invisible?,
            active: plan.active == true,
            is_recommended: plan.is_recommended == true,
            features: central_features(plan),
            app_features: plan.features,
            created_at: plan.created_at,
            updated_at: plan.updated_at
          }

          # Sempre incluir contagem de assinaturas ativas para o dashboard
          # Usuários com plan_id preenchido têm plano ativo
          base[:active_subscriptions] = plan.price_cents.to_i.positive? ? plan.users.where("premium_until > ?", Time.current).count : plan.users.count
          
          if detailed
            base.merge!(
              payments_count: plan.payments.count
            )
          end

          base
        end

        # Formata o preço para exibição
        def format_price(cents, currency)
          return 'Grátis' if cents == 0
          
          Money.new(cents, currency).format
        rescue
          "#{cents / 100.0} #{currency}"
        end
      end
    end
  end
end
