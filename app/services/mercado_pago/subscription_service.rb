module MercadoPago
  # Assinatura mensal no cartão de crédito (Mercado Pago Assinaturas). Ver Subscription.
  #
  #   start!(user:, plan:)  — cria a assinatura (pendente) e devolve a Subscription com o
  #                           init_point: a página do Mercado Pago onde a pessoa cadastra o
  #                           cartão. O número do cartão nunca passa por aqui.
  #   sync!(subscription)   — lê a assinatura e as cobranças no Mercado Pago e aplica aqui:
  #                           situação, próxima cobrança e um Payment por cobrança (a aprovada
  #                           estende o plano). Idempotente — webhook, retorno da página e o
  #                           SyncSubscriptionsJob chamam a mesma coisa.
  #   cancel!(subscription, by:) — para as próximas cobranças; o plano vale até o fim do
  #                           período pago.
  #   handle_notification(topic, id) — webhooks subscription_preapproval e
  #                           subscription_authorized_payment (ver WebhookService).
  class SubscriptionService
    # external_reference da assinatura no Mercado Pago: identifica as nossas (a mesma conta
    # pode ter outras integrações) e aponta para a Subscription local
    REFERENCE_PREFIX = "geomatch-subscription:".freeze

    PREAPPROVAL_TOPICS        = %w[subscription_preapproval preapproval].freeze
    AUTHORIZED_PAYMENT_TOPICS = %w[subscription_authorized_payment authorized_payment].freeze

    class Error < StandardError; end

    def self.subscription_topic?(topic)
      (PREAPPROVAL_TOPICS + AUTHORIZED_PAYMENT_TOPICS).include?(topic.to_s)
    end

    def initialize(client: nil)
      @client = client
    end

    # ── Assinar ───────────────────────────────────────────────────────
    def start!(user:, plan:)
      raise Error, "Plano indisponível para assinatura" unless plan.active? && plan.price_cents.to_i.positive?

      current = user.subscriptions.authorized.find_by(plan: plan)
      return current if current

      # Assinaturas que ficaram pela metade (a pessoa saiu da página do Mercado Pago)
      user.subscriptions.pending.find_each { |old| cancel!(old, by: "replaced", quietly: true) }

      subscription = user.subscriptions.create!(
        plan:             plan,
        status:           "pending",
        amount_cents:     plan.price_cents,
        amount_currency:  plan.price_currency,
        frequency_months: plan.duration_months
      )

      begin
        data = client.create_preapproval(preapproval_body(subscription, user, plan))
      rescue StandardError
        subscription.update_columns(status: "cancelled", cancelled_at: Time.current, cancelled_by: "error")
        raise
      end

      raise SubscriptionClient::ProviderError, "Mercado Pago não devolveu a página da assinatura" if data["init_point"].blank?

      subscription.update!(mp_preapproval_id: data["id"].to_s, init_point: data["init_point"], mp_payload: data)
      subscription
    end

    # ── Sincronizar com o Mercado Pago ────────────────────────────────
    def sync!(subscription)
      return subscription if subscription.mp_preapproval_id.blank?

      data = client.preapproval(subscription.mp_preapproval_id)
      charges = client.authorized_payments_for(subscription.mp_preapproval_id)

      subscription.with_lock do
        apply_preapproval!(subscription, data)
        charges.sort_by { |charge| charge["date_created"].to_s }.each { |charge| record_charge!(subscription, charge) }
      end

      replace_other_subscriptions!(subscription) if subscription.authorized?
      subscription
    end

    # ── Cancelar ──────────────────────────────────────────────────────
    # quietly: falha no Mercado Pago não interrompe (só registra) — para assinaturas
    # pendentes, que não cobram nada mesmo
    def cancel!(subscription, by:, quietly: false)
      return subscription unless subscription.cancellable?

      if subscription.mp_preapproval_id.present?
        begin
          client.update_preapproval(subscription.mp_preapproval_id, status: "cancelled")
        rescue SubscriptionClient::ProviderError => e
          raise unless quietly

          Rails.logger.warn "[Subscription] Não deu para cancelar #{subscription.mp_preapproval_id} no Mercado Pago: #{e.message}"
        end
      end

      subscription.update!(status: "cancelled", cancelled_at: Time.current, cancelled_by: by)
      subscription
    end

    # Conta apagada ou banida: nenhuma cobrança pode continuar. Devolve as que falharam.
    def cancel_all!(user, by:)
      user.subscriptions.open.to_a.reject do |subscription|
        cancel!(subscription, by: by)
        true
      rescue StandardError => e
        Rails.logger.error "[Subscription] FALHA ao cancelar a assinatura #{subscription.mp_preapproval_id} " \
                           "(User##{user.id}, #{by}): #{e.class}: #{e.message} — cancele no painel do Mercado Pago"
        false
      end
    end

    # ── Webhooks ──────────────────────────────────────────────────────
    def handle_notification(topic, resource_id)
      return if resource_id.blank?

      preapproval_id =
        if AUTHORIZED_PAYMENT_TOPICS.include?(topic.to_s)
          client.authorized_payment(resource_id)["preapproval_id"]
        else
          resource_id
        end

      sync_preapproval!(preapproval_id.to_s)
    end

    # Notificação "payment" de uma cobrança de assinatura (não há Payment local com o
    # external_reference do Checkout Pro). Devolve true se era nossa.
    def handle_payment(mp_payment)
      preapproval_id = mp_payment.dig("metadata", "preapproval_id").presence ||
                       mp_payment.dig("point_of_interaction", "transaction_data", "subscription_id").presence
      return sync_preapproval!(preapproval_id.to_s).present? if preapproval_id

      subscription = find_by_reference(mp_payment["external_reference"])
      return false unless subscription

      sync!(subscription)
      true
    end

    private

    def client
      @client ||= SubscriptionClient.new
    end

    def preapproval_body(subscription, user, plan)
      {
        reason:             "GeoMatch #{plan.name}",
        external_reference: "#{REFERENCE_PREFIX}#{subscription.id}",
        payer_email:        user.email,
        auto_recurring: {
          frequency:          subscription.frequency_months,
          frequency_type:     "months",
          transaction_amount: subscription.amount.to_f,
          currency_id:        subscription.amount_currency
        },
        back_url: "#{base_url}/assinatura/retorno",
        status:   "pending"
      }
    end

    def base_url
      url = ENV["APP_BASE_URL"].presence || Rails.application.routes.default_url_options[:host].presence
      raise SubscriptionClient::ConfigurationError, "APP_BASE_URL não configurado" if url.blank?

      url = "https://#{url}" unless url.to_s.start_with?("http")
      url.to_s.delete_suffix("/")
    end

    def sync_preapproval!(preapproval_id)
      return if preapproval_id.blank?

      subscription = Subscription.find_by(mp_preapproval_id: preapproval_id)
      return sync!(subscription) if subscription

      # Não achou pelo id: ou a resposta da criação se perdeu (a assinatura existe aqui
      # sem o id), ou a conta foi apagada e o Mercado Pago ainda cobra
      data = client.preapproval(preapproval_id)
      return unless data["external_reference"].to_s.start_with?(REFERENCE_PREFIX)

      subscription = find_by_reference(data["external_reference"])
      if subscription
        subscription.update!(mp_preapproval_id: preapproval_id)
        sync!(subscription)
      elsif data["status"].to_s != "cancelled"
        Rails.logger.warn "[Subscription] Assinatura #{preapproval_id} sem conta no GeoMatch — cancelando no Mercado Pago"
        client.update_preapproval(preapproval_id, status: "cancelled")
        nil
      end
    end

    def find_by_reference(reference)
      reference = reference.to_s
      return nil unless reference.start_with?(REFERENCE_PREFIX)

      id = reference.delete_prefix(REFERENCE_PREFIX)
      id.match?(WebhookService::UUID_FORMAT) ? Subscription.find_by(id: id) : nil
    end

    STATUS_MAP = {
      "pending"    => "pending",
      "authorized" => "authorized",
      "paused"     => "paused",
      "cancelled"  => "cancelled",
      "finished"   => "cancelled"
    }.freeze

    def apply_preapproval!(subscription, data)
      status = STATUS_MAP.fetch(data["status"].to_s, subscription.status)
      attrs = {
        status:            status,
        next_payment_date: parse_time(data["next_payment_date"]),
        payment_method_id: data["payment_method_id"].presence || subscription.payment_method_id,
        mp_payload:        data,
        last_synced_at:    Time.current
      }
      attrs[:authorized_at] = Time.current if status == "authorized" && subscription.authorized_at.nil?
      if status == "cancelled" && subscription.cancelled_at.nil?
        attrs[:cancelled_at] = Time.current
        attrs[:cancelled_by] = subscription.cancelled_by || "mercado_pago"
      end
      subscription.update!(attrs)
    end

    # Uma cobrança mensal (authorized_payment) vira um Payment. Só existe pagamento
    # depois que o Mercado Pago tenta cobrar (antes, a cobrança está "scheduled").
    def record_charge!(subscription, charge)
      mp_payment = charge["payment"].is_a?(Hash) ? charge["payment"] : {}
      mp_payment_id = mp_payment["id"].to_s
      return if mp_payment_id.blank?

      payment = subscription.payments.find_by(mercado_pago_payment_id: mp_payment_id) ||
                subscription.payments.create!(
                  user:                    subscription.user,
                  plan:                    subscription.plan,
                  payment_type:            "subscription_charge",
                  mercado_pago_payment_id: mp_payment_id
                )

      details = mp_payment.merge(
        "id"                    => mp_payment_id,
        "authorized_payment_id" => charge["id"],
        "preapproval_id"        => charge["preapproval_id"],
        "transaction_amount"    => charge["transaction_amount"],
        "debit_date"            => charge["debit_date"]
      )

      case mp_payment["status"].to_s
      when "approved"
        if payment.may_approve?
          payment.approve!(details)
          subscription.update!(last_charged_at: parse_time(charge["debit_date"]) || Time.current)
        end
      when "rejected", "cancelled"
        payment.reject!(details) if payment.may_reject?
      when "pending", "in_process", "authorized"
        payment.pending!(details) if payment.may_pending?
      when "refunded", "charged_back"
        payment.refund!(details) if payment.may_refund?
      end
    end

    # Assinou outro plano (ou de novo): a assinatura anterior para de cobrar
    def replace_other_subscriptions!(subscription)
      subscription.user.subscriptions.open.where.not(id: subscription.id).find_each do |other|
        cancel!(other, by: "replaced", quietly: other.pending?)
      rescue StandardError => e
        Rails.logger.error "[Subscription] Não deu para cancelar a assinatura antiga #{other.mp_preapproval_id}: #{e.message}"
      end
    end

    def parse_time(value)
      value.present? ? Time.zone.parse(value.to_s) : nil
    rescue ArgumentError
      nil
    end
  end
end
