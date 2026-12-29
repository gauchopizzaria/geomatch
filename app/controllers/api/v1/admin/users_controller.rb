module Api
  module V1
    module Admin
      # GET   /api/v1/admin/users          → lista paginada
      # PATCH /api/v1/admin/users/:id/ban  → bane ou desbane a conta
      class UsersController < BaseController
        PAGE_SIZE = 30

        def index
          @users = User
            .includes(:plan, :latest_approved_payment)
            .order(created_at: :desc)
            .page(params[:page])
            .per(PAGE_SIZE)

          # Filtros textuais
          if params[:q].present?
            term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%"
            @users = @users.where('users.email ILIKE :t OR users.username ILIKE :t', t: term)
          end
          @users = @users.where(verified: params[:verified] == 'true')  if %w[true false].include?(params[:verified])
          @users = @users.where.not(banned_at: nil)                    if params[:banned] == 'true'
          @users = @users.where(admin: true)                           if params[:admins] == 'true'

          # Filtro por plano
          @users = @users.where(plan_id: params[:plan_id])             if params[:plan_id].present?

          # Filtros de localização (colunas dedicadas, case-insensitive)
          @users = @users.where('city ILIKE ?',    "%#{params[:city]}%")    if params[:city].present?
          @users = @users.where('state ILIKE ?',   "%#{params[:state]}%")   if params[:state].present?
          @users = @users.where('country ILIKE ?', "%#{params[:country]}%") if params[:country].present?

          # Filtro demográfico
          @users = @users.where(gender: gender_db(params[:gender]))    if params[:gender].present?
          @users = apply_age_range(@users, params[:age_range])         if params[:age_range].present?

          # Filtro por escolaridade (enum integer → string key)
          if params[:education_level].present?
            level = User.education_levels[params[:education_level]]
            @users = @users.where(education_level: level) if level
          end
        end

        # GET /api/v1/admin/users/:id — ficha completa (gaveta do usuário na Central)
        def show
          user = User.includes(:plan, :wallet).find(params[:id])
          match_ids = Match.where('user_id = :id OR matched_user_id = :id', id: user.id).pluck(:id)

          render json: {
            id: user.id, name: user.display_name, email: user.email, avatar_url: avatar_for(user),
            gender: gender_key(user.gender), age: user.age, city: user.city, state: user.state,
            plan_id: user.plan_id, plan: user.plan&.name, plan_is_admin_grant: user.latest_approved_payment&.admin_grant? || false,
            premium_until: user.premium_until&.iso8601,
            education_level: user.education_level,
            admin: user.admin?, verified: user.verified? == true, banned: user.banned?, banned_at: user.banned_at&.iso8601,
            ban: (ban_json(user) if user.banned?),
            is_online: online?(user), created_at: user.created_at&.iso8601, last_seen_at: user.last_seen_at&.iso8601,
            matches_count:   match_ids.size,
            messages_count:  Message.where(sender_id: user.id).count,
            likes_given:     Like.where(liker_id: user.id, is_like: true).count,
            likes_received:  Like.where(liked_id: user.id, is_like: true).count,
            reports_made:    Report.where(reporter_id: user.id).count,
            reports_against: Report.reported_user_column? ? Report.where(reported_user_id: user.id).count : 0,
            blocks_received: Block.where(blocked_id: user.id).count,
            wallet_cents:    user.wallet&.balance_cents.to_i,
            mimos: {
              sent_cents:     MimoTransaction.completed.where(sender_id: user.id).sum(:price_cents).to_i,
              received_cents: MimoTransaction.completed.where(receiver_id: user.id).sum(:receiver_value_cents).to_i
            },
            subscription: user_subscription(user),
            devices: devices_for(user),
            timeline: timeline_for(user)
          }
        rescue ActiveRecord::RecordNotFound
          api_not_found('Usuário não encontrado.')
        end

        # PATCH /api/v1/admin/users/:id/update_subscription
        def update_subscription
          @user         = User.find(params[:id])
          plan          = Plan.find(params[:plan_id])
          old_plan_name = @user.plan&.name  # captura ANTES da transação

          ActiveRecord::Base.transaction do
            payment = Payment.create!(
              user:         @user,
              plan:         plan,
              payment_type: :admin_grant
            )
            payment.approve!

            AdminLog.create!(
              admin_id:    current_api_user.id,
              action:      'plan_change',
              target_id:   @user.id,
              target_type: 'User',
              details: {
                from_plan:  old_plan_name,
                to_plan:    plan.name,
                granted_by: current_api_user.email
              }
            )
          end

          render json: {
            id:                  @user.id,
            plan_id:             plan.id,
            plan_name:           plan.name,
            plan_is_admin_grant: true,
            message:             'Plano atualizado como cortesia (admin_grant).'
          }
        rescue ActiveRecord::RecordNotFound
          api_not_found('Usuário ou plano não encontrado.')
        rescue ActiveRecord::RecordInvalid => e
          render json: { error: e.message }, status: :unprocessable_entity
        rescue AASM::InvalidTransition => e
          Rails.logger.warn "[Admin::Users] transição inválida: #{e.message}"
          render json: { error: 'Não foi possível mudar o plano agora: o pagamento está num estado que não permite.' }, status: :unprocessable_entity
        end

        # PATCH /api/v1/admin/users/:id/ban
        def ban
          @user = User.find(params[:id])

          # Impede banir outro admin acidentalmente
          if @user.admin?
            return render json: { error: 'Não é possível banir um administrador.' }, status: :unprocessable_entity
          end

          if @user.banned?
            @user.unban!
            audit!('unban_user', @user, email: @user.email)
            render json: { id: @user.id, banned: false, banned_at: nil, message: 'Conta reativada.' }
          else
            reason = ban_reason_param
            return render(json: { error: 'Escolha o motivo que a pessoa vai ler.' }, status: :unprocessable_entity) unless reason

            @user.ban!
            audit!('ban_user', @user, email: @user.email, reason: reason, saldo_cents: @user.ban_balance_cents,
                                      prazo: (@user.ban_balance_cents.positive? ? @user.ban_withdraw_deadline.iso8601 : nil))
            BanNoticeJob.perform_later(@user.id, reason)
            render json: { id: @user.id, banned: true, banned_at: @user.banned_at.iso8601, message: 'Conta suspensa. A pessoa foi avisada.',
                           ban: ban_json(@user) }
          end
        rescue ActiveRecord::RecordNotFound
          api_not_found('Usuário não encontrado.')
        end

        private

        def user_subscription(user)
          sub = user.subscriptions.authorized.order(created_at: :desc).first
          sub && { plan: sub.plan.name, next_payment_date: sub.next_payment_date&.iso8601 }
        rescue StandardError
          nil
        end

        # Aparelhos com notificação ativa (o app não guarda versão nem IP)
        def devices_for(user)
          list = []
          list << { platform: 'iPhone', app_version: '—', last_ip_city: user.city } if user.apns_token.present?
          list << { platform: 'Android', app_version: '—', last_ip_city: user.city } if user.fcm_token.present?
          list << { platform: 'Navegador', app_version: '—', last_ip_city: user.city } if user.push_subscriptions.exists?
          list
        end

        # Fatos marcantes da conta, do mais recente para o mais antigo
        def timeline_for(user)
          events = [ { at: user.created_at, text: 'Criou a conta' } ]
          events << { at: user.banned_at, text: 'Conta banida' } if user.banned_at
          user.payments.approved.includes(:plan).order(paid_at: :desc).limit(5).each do |payment|
            label = payment.admin_grant? ? "Cortesia do plano #{payment.plan&.name}" : payment.plan ? "Pagou o plano #{payment.plan.name}" : 'Pagamento aprovado'
            events << { at: payment.paid_at || payment.updated_at, text: label } if payment.plan_id || !payment.wallet_deposit?
          end
          MimoTransaction.completed.where(sender_id: user.id).order(created_at: :desc).limit(3).each do |mimo|
            events << { at: mimo.created_at, text: "Enviou um mimo: #{mimo.display_label}" }
          end
          user.withdrawal_requests.order(created_at: :desc).limit(3).each do |request|
            events << { at: request.created_at, text: "Pediu saque de #{Money.new(request.amount_cents, 'BRL').format}" }
          end
          if Report.reported_user_column?
            Report.where(reported_user_id: user.id).order(created_at: :desc).limit(3).each do |report|
              events << { at: report.created_at, text: "Foi denunciado (#{report.category})" }
            end
          end
          events.compact.select { |event| event[:at] }.sort_by { |event| event[:at] }.reverse.first(12)
                .map { |event| { at: event[:at].iso8601, text: event[:text] } }
        end

        # age_range: "18-25", "26-35", "36-45", "46+"
        def apply_age_range(scope, range)
          case range
          when '18-25' then scope.filter_by_age(18, 25)
          when '26-35' then scope.filter_by_age(26, 35)
          when '36-45' then scope.filter_by_age(36, 45)
          when '46+'   then scope.filter_by_age(46, 120)
          else scope
          end
        end
      end
    end
  end
end
