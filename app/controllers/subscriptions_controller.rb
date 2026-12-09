# Assinatura mensal no cartão de crédito (Mercado Pago Assinaturas) — ver Subscription.
#
#   POST   /assinatura          "Assinar" em /plans: cria a assinatura e leva à página do
#                               Mercado Pago (cadastro do cartão)
#   GET    /assinatura/retorno  volta do Mercado Pago: confere na hora (sem esperar o
#                               webhook) e leva a Meu Perfil com o resultado
#   DELETE /assinatura          "Cancelar assinatura" em Meu Perfil
class SubscriptionsController < ApplicationController
  before_action :authenticate_user!

  def create
    plan = Plan.find(params.require(:plan_id))
    subscription = service.start!(user: current_user, plan: plan)

    if subscription.authorized?
      redirect_to my_profile_path, notice: "Você já tem a assinatura do #{plan.name} ativa."
    else
      redirect_to subscription.init_point, allow_other_host: true
    end
  rescue ActiveRecord::RecordNotFound, ActionController::ParameterMissing
    redirect_to plans_path, alert: "Plano não encontrado. Escolha um plano para continuar."
  rescue MercadoPago::SubscriptionService::Error, MercadoPago::SubscriptionClient::ConfigurationError,
         MercadoPago::SubscriptionClient::ProviderError => e
    Rails.logger.error "[Subscription] Falha ao iniciar a assinatura do plano #{params[:plan_id].inspect} " \
                       "para User##{current_user.id}: #{e.class}: #{e.message}"
    redirect_to plans_path, alert: "Não deu para abrir a assinatura agora. Tente de novo em instantes."
  end

  def callback
    subscription = current_user.subscriptions.find_by(mp_preapproval_id: params[:preapproval_id].to_s) ||
                   current_user.subscriptions.order(created_at: :desc).first
    return redirect_to(plans_path) unless subscription

    begin
      service.sync!(subscription)
    rescue StandardError => e
      # O webhook e o SyncSubscriptionsJob terminam o serviço
      Rails.logger.warn "[Subscription] Retorno sem conseguir conferir #{subscription.mp_preapproval_id}: #{e.class}: #{e.message}"
    end

    redirect_to my_profile_path, **callback_message(subscription.reload)
  end

  def destroy
    subscription = current_user.subscriptions.open.order(created_at: :desc).first
    return redirect_to(my_profile_path, alert: "Você não tem assinatura ativa.") unless subscription

    service.cancel!(subscription, by: "user")
    until_label = current_user.premium_until&.future? ? " Você continua com o #{subscription.plan.name} até #{I18n.l(current_user.premium_until.to_date, format: '%d/%m/%Y')}." : ""
    redirect_to my_profile_path, notice: "Assinatura cancelada. Nenhuma nova cobrança será feita.#{until_label}"
  rescue MercadoPago::SubscriptionClient::ProviderError, MercadoPago::SubscriptionClient::ConfigurationError => e
    Rails.logger.error "[Subscription] Falha ao cancelar #{subscription&.mp_preapproval_id} (User##{current_user.id}): #{e.message}"
    redirect_to my_profile_path, alert: "Não deu para cancelar agora. Tente de novo em instantes."
  end

  private

  def service
    @service ||= MercadoPago::SubscriptionService.new
  end

  def callback_message(subscription)
    plan_name = subscription.plan.name
    if subscription.authorized? && subscription.payments.approved.exists?
      { notice: "Assinatura do #{plan_name} ativa! A cobrança é feita todo mês no seu cartão." }
    elsif subscription.authorized?
      { notice: "Assinatura confirmada! O #{plan_name} é liberado assim que o Mercado Pago aprovar a primeira cobrança." }
    elsif subscription.pending?
      { alert: "A assinatura não foi concluída. Quando quiser, é só tocar em Assinar de novo." }
    else
      { alert: "O Mercado Pago não aprovou a assinatura. Tente com outro cartão de crédito." }
    end
  end
end
