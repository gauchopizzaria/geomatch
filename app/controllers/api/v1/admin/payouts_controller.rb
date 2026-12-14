module Api
  module V1
    module Admin
      # Fila de saques da Central (tela "Carteira e saques").
      #
      #   GET   /api/v1/admin/payouts?status=pending|approved|paid|rejected&page
      #   PATCH /api/v1/admin/payouts/:id/approve    → WithdrawalService.approve! (Pix automático
      #                                                pelo Banco Inter / Mercado Pago, ou manual)
      #   PATCH /api/v1/admin/payouts/:id/reject     { reason } → valor volta para a carteira
      #   PATCH /api/v1/admin/payouts/:id/mark_paid  → modo manual: o Pix já foi enviado por fora
      #   PATCH /api/v1/admin/payouts/:id/return_to_wallet { reason } → aprovado que não vai ser
      #                                                pago (chave inválida etc.): volta para a carteira
      #
      # Mesmas regras da tela Rails /admin/saques (que continua com o detalhe do envio:
      # atualizar status e tentar de novo).
      class PayoutsController < BaseController
        FLAG_LABELS = {
          "new_account" => "Conta com menos de 7 dias",
          "no_kyc"      => "Sem verificação de identidade",
          "few_senders" => "Recebeu de 1–2 contas só",
          "velocity"    => "Muitos mimos em poucas horas",
          "high_amount" => "Valor acima do normal"
        }.freeze
        FLAG_WEIGHTS = { "new_account" => 25, "no_kyc" => 20, "few_senders" => 30, "velocity" => 20, "high_amount" => 15 }.freeze
        HIGH_AMOUNT_CENTS = 100_000

        before_action :set_request, except: :index

        def index
          scope = WithdrawalRequest.includes(user: :wallet).order(created_at: :desc)
          scope = scope.where(status: params[:status]) if %w[pending approved paid rejected].include?(params[:status])
          rows, pagination = paginate(scope, per: 30)
          render json: { payouts: rows.map { |request| payout_json(request) }, pagination: pagination,
                         mode: payout_mode, provider: provider_info }
        end

        def approve
          WithdrawalService.approve!(@request, admin: current_api_user)
          audit!("payout_approved", @request, amount_cents: @request.amount_cents, user_id: @request.user_id, mode: payout_mode)
          render json: { payout: payout_json(@request.reload), mode: payout_mode }
        end

        def reject
          reason = params[:reason].to_s.strip.presence
          WithdrawalService.reject!(@request, admin: current_api_user, reason: reason)
          audit!("payout_rejected", @request, amount_cents: @request.amount_cents, user_id: @request.user_id, reason: reason)
          render json: { payout: payout_json(@request.reload) }
        end

        def mark_paid
          if @request.payout_in_flight?
            return render json: { error: "Este Pix está com o #{PixPayoutService.provider_label}: ele dá baixa sozinho quando confirmar." }, status: :unprocessable_entity
          end

          WithdrawalService.mark_paid!(@request, admin: current_api_user)
          audit!("payout_paid", @request, amount_cents: @request.amount_cents, user_id: @request.user_id)
          render json: { payout: payout_json(@request.reload) }
        end

        def return_to_wallet
          reason = params[:reason].to_s.strip.presence
          WithdrawalService.return_to_wallet!(@request, admin: current_api_user, reason: reason)
          audit!("payout_returned", @request, amount_cents: @request.amount_cents, user_id: @request.user_id, reason: reason)
          render json: { payout: payout_json(@request.reload) }
        end

        rescue_from WithdrawalService::InvalidStateError do |e|
          render json: { error: "Não foi possível: #{e.message}." }, status: :unprocessable_entity
        end

        private

        def set_request
          @request = WithdrawalRequest.find(params[:id])
        end

        def payout_mode
          mode = PixPayoutService.mode
          mode == :misconfigured ? "manual" : mode.to_s
        end

        # Provedor do Pix de saque e, no Inter, o saldo da conta de onde o Pix sai
        def provider_info
          key = PixPayoutService.provider_key
          info = { key: key, label: PixPayoutService.provider_label(key),
                   approved_total_cents: WithdrawalRequest.where(status: "approved").sum(:amount_cents),
                   min_withdrawal_cents: WithdrawalService.minimum_amount_cents }
          info[:balance_cents] = PixPayoutService.provider_balance_cents if key == "inter" && payout_mode != "manual"
          info
        end

        def payout_json(request)
          user = request.user
          received = MimoTransaction.completed.where(receiver_id: user.id, created_at: 30.days.ago..)
          flags = risk_flags(request, user, received)

          { id: request.id, status: request.status, amount_cents: request.amount_cents,
            pix_key_type: request.pix_key_type.to_s, pix_key_masked: mask_key(request.pix_key, request.pix_key_type),
            created_at: request.created_at.iso8601, processed_at: request.processed_at&.iso8601,
            reject_reason: request.status == "rejected" ? request.admin_notes : nil,
            holder_name: request.holder_name, holder_cpf_masked: request.holder_cpf.present? ? PixKey.mask("cpf", request.holder_cpf) : nil,
            payout_status: request.payout_status, payout_error: request.payout_error,
            payout_in_flight: request.payout_in_flight?, awaiting_bank_approval: request.awaiting_bank_approval?,
            user: user_lite(user).merge(
              account_age_days: ((Time.current - user.created_at) / 1.day).floor,
              wallet_cents: user.wallet&.balance_cents.to_i,
              mimos_received_30d: received.count,
              distinct_senders_30d: received.distinct.count(:sender_id)
            ),
            risk: { score: [ flags.sum { |key| FLAG_WEIGHTS[key] }, 100 ].min,
                    flags: flags.map { |key| { key: key, label: FLAG_LABELS[key] } } } }
        end

        def risk_flags(request, user, received)
          flags = []
          flags << "new_account" if user.created_at > 7.days.ago
          flags << "no_kyc" unless user.verified?
          count = received.count
          flags << "few_senders" if count.positive? && received.distinct.count(:sender_id) <= 2
          flags << "velocity" if received.where(created_at: 6.hours.ago..).count >= 10
          flags << "high_amount" if request.amount_cents >= HIGH_AMOUNT_CENTS
          flags
        end

        def mask_key(key, type)
          value = key.to_s
          return "" if value.empty?

          digits = value.gsub(/\D/, "")
          case type.to_s
          when "cpf"   then digits.size == 11 ? "***.#{digits[3, 3]}.#{digits[6, 3]}-**" : "***"
          when "email" then value.sub(/\A(.{2}).*(@.*)\z/, '\1•••\2')
          when "phone" then "••••-#{digits[-4..]}"
          else "••••-#{value[-4..]}"
          end
        end
      end
    end
  end
end
