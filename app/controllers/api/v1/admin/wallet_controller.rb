module Api
  module V1
    module Admin
      # Carteira na Central: resumo (custódia, saques, depósitos, conciliação) e extrato geral.
      class WalletController < BaseController
        # GET /api/v1/admin/wallet/summary
        def summary
          since = 30.days.ago
          pending = WithdrawalRequest.where(status: "pending")
          paid = WithdrawalRequest.where(status: "paid").where.not(processed_at: nil)
          hours = paid.where(processed_at: 90.days.ago..).pluck(:created_at, :processed_at).map { |a, b| (b - a) / 3600.0 }
          last_check = WalletReconciliation.order(created_at: :desc).first

          render json: {
            custody_cents: UserWallet.sum(:balance_cents).to_i,
            pending_payouts_cents: pending.sum(:amount_cents).to_i,
            pending_payouts_count: pending.count,
            approved_payouts_count: WithdrawalRequest.where(status: "approved").count,
            deposits_30d_cents: deposits.where(paid_at: since..).sum(:deposit_amount_cents).to_i,
            withdrawals_30d_cents: paid.where(processed_at: since..).sum(:amount_cents).to_i,
            avg_payout_hours: hours.empty? ? nil : (hours.sum / hours.size).round(1),
            reconciliation: {
              last_run_at: last_check&.created_at&.iso8601,
              status: last_check&.status,
              divergences: last_check ? WalletReconciliation.where(created_at: last_check.created_at.beginning_of_day..).where.not(discrepancy_cents: 0).count : 0,
              pending_deposits: Payment.where(payment_type: "wallet_deposit", state: %w[created pending]).where(created_at: 2.days.ago..).count,
              # Vouchers de parceiro (item 16): a retirar e o que falta pagar a cada parceiro
              vouchers: VoucherRules.reconciliation
            },
            daily: daily(since, paid)
          }
        end

        # GET /api/v1/admin/wallet/ledger — movimentos recentes das carteiras, montados a
        # partir de depósitos, saques e mimos (o app não guarda um extrato linha a linha,
        # então "saldo depois" não existe e vem vazio).
        def ledger
          limit = 60
          entries = []
          deposits.where.not(paid_at: nil).includes(:user).order(paid_at: :desc).limit(limit).each do |payment|
            entries << entry("dep-#{payment.id}", payment.paid_at, "deposit", payment.user, payment.deposit_amount_cents.to_i, "Depósito #{payment.mercado_pago_payment_id}")
          end
          WithdrawalRequest.where(status: "paid").includes(:user).order(processed_at: :desc).limit(limit).each do |request|
            entries << entry("wd-#{request.id}", request.processed_at || request.updated_at, "withdrawal", request.user, -request.amount_cents, "Saque Pix #{request.id.to_s.first(8)}")
          end
          # Planos pagos com o saldo (PlanWalletPaymentService): saem da carteira e viram receita
          Payment.approved.plan_purchase.where(provider: PlanWalletPaymentService::PROVIDER).where.not(paid_at: nil)
                 .includes(:user, :plan).order(paid_at: :desc).limit(limit).each do |payment|
            cents = payment.provider_payload.is_a?(Hash) ? payment.provider_payload["amount_cents"].to_i : payment.plan&.price_cents.to_i
            entries << entry("pl-#{payment.id}", payment.paid_at, "plan", payment.user, -cents, "Plano #{payment.plan&.name} (saldo)")
          end
          MimoTransaction.where(status: %w[completed refunded]).includes(:sender, :receiver).order(created_at: :desc).limit(limit).each do |mimo|
            ref = "Mimo #{mimo.id.to_s.first(8)}"
            entries << entry("ms-#{mimo.id}", mimo.created_at, "mimo_sent", mimo.sender, -mimo.price_cents, "#{ref} (saldo)") if mimo.payment_id.nil?
            entries << entry("mr-#{mimo.id}", mimo.created_at, "mimo_received", mimo.receiver, mimo.receiver_value_cents, ref) if mimo.receiver
            entries << entry("fe-#{mimo.id}", mimo.created_at, "fee", nil, mimo.platform_fee_cents, "Taxa #{ref}") if mimo.platform_fee_cents.positive?
            if mimo.status == "refunded"
              entries << entry("rf-#{mimo.id}", mimo.updated_at, "refund", mimo.sender, mimo.price_cents, "Estorno #{ref}")
              entries << entry("rd-#{mimo.id}", mimo.updated_at, "refund", mimo.receiver, -mimo.receiver_value_cents, "Estorno #{ref}") if mimo.receiver
            end
          end

          render json: { entries: entries.sort_by { |e| e[:created_at].to_s }.reverse.first(limit) }
        end

        # GET /api/v1/admin/wallet/banned — contas banidas que ainda têm dinheiro na
        # carteira (item 10): motivo, saldo e o prazo de 48 horas para sacar. Depois do
        # prazo o valor continua guardado e sai pelo suporte.
        def banned
          users = User.where.not(banned_at: nil).joins(:wallet).where("user_wallets.balance_cents > 0")
                      .includes(:wallet).order(banned_at: :desc).limit(200)
          render json: {
            accounts: users.map { |user| user_lite(user).merge(ban: ban_json(user)) },
            total_cents: users.sum { |user| user.ban_balance_cents }
          }
        end

        private

        def deposits
          Payment.approved.where(payment_type: "wallet_deposit")
        end

        def entry(id, at, type, user, cents, reference)
          { id: id, created_at: at&.iso8601, type: type,
            user: user ? { id: user.id, name: user.display_name } : { id: nil, name: "GeoMatch" },
            amount_cents: cents, balance_after_cents: nil, reference: reference }
        end

        def daily(since, paid)
          dep = deposits.where(paid_at: since..).group(Arel.sql("DATE(paid_at AT TIME ZONE 'America/Sao_Paulo')")).sum(:deposit_amount_cents)
          out = paid.where(processed_at: since..).group(Arel.sql("DATE(processed_at AT TIME ZONE 'America/Sao_Paulo')")).sum(:amount_cents)
          (0..29).to_a.reverse.map do |back|
            day = (Time.current - back.days).in_time_zone("Brasilia").to_date
            { date: day.iso8601, deposits_cents: dep[day].to_i, withdrawals_cents: out[day].to_i }
          end
        end
      end
    end
  end
end
