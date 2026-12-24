# frozen_string_literal: true

# Cancela no Mercado Pago a assinatura de cartão (preapproval) de uma conta encerrada ou
# banida quando a tentativa na hora falhou (User#cancel_card_subscriptions).
#
# A linha em `subscriptions` já pode ter sumido junto com o usuário, por isso o job
# recebe só o id do Mercado Pago. Antes de cancelar, consulta: se já está cancelada, acabou.
# Tenta de novo com espera crescente; se ainda falhar na última tentativa, manda o alerta
# para o suporte cancelar à mão no painel do Mercado Pago (nenhuma cobrança pode continuar).
class CancelPreapprovalJob < ApplicationJob
  queue_as :default

  ATTEMPTS = 8

  retry_on MercadoPago::SubscriptionClient::ProviderError,
           MercadoPago::SubscriptionClient::ConfigurationError,
           wait: :polynomially_longer, attempts: ATTEMPTS do |job, error|
    preapproval_id, user_id, reason = job.arguments
    Rails.logger.error "[CancelPreapprovalJob] DESISTIU de cancelar #{preapproval_id} (User##{user_id}, #{reason}): " \
                       "#{error.class}: #{error.message} — cancele no painel do Mercado Pago"
    AccountDeletionMailer.subscription_cancel_failed(
      preapproval_id: preapproval_id, user_id: user_id, reason: reason, error: "#{error.class}: #{error.message}"
    ).deliver_later
  end

  def perform(preapproval_id, user_id = nil, reason = "account_deleted")
    return if preapproval_id.blank?

    client = MercadoPago::SubscriptionClient.new
    current = client.preapproval(preapproval_id)
    status  = (current["status"] || current[:status]).to_s
    return if status == "cancelled"

    client.update_preapproval(preapproval_id, status: "cancelled")
    Rails.logger.info "[CancelPreapprovalJob] Assinatura #{preapproval_id} cancelada (User##{user_id}, #{reason})"
  end
end
