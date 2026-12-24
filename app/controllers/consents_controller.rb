# Aceites e autorizações (LGPD) de quem já tem conta.
#
#   GET  /aceite                          → tela de novo aceite (Termos e Política na versão atual)
#   POST /aceite                          → grava o aceite e segue para o app
#   POST /privacidade/autorizacoes/:kind  → liga ou retira uma autorização opcional
#
# Quem ainda não aceitou a versão atual (LegalDocuments) é mandado para /aceite pelo
# ApplicationController#require_current_legal_consent!. Daqui dá para sair ou
# encerrar a conta; Termos, Política, suporte e exclusão continuam abertos.
class ConsentsController < ApplicationController
  before_action :authenticate_user!
  skip_before_action :require_current_legal_consent!, raise: false
  skip_before_action :require_onboarding!, raise: false

  def show
    return redirect_to(after_consent_path) if current_user.accepted_current_legal_terms?

    @marketing_granted = current_user.consent_granted?("marketing")
  end

  def create
    unless accepted?(:terms_of_use) && accepted?(:data_policy)
      @marketing_granted = accepted?(:marketing_opt_in)
      flash.now[:alert] = "Para continuar, marque as duas caixas obrigatórias."
      return render :show, status: :unprocessable_entity
    end

    unless UserConsent.available?
      return redirect_to(after_consent_path)
    end

    current_user.accept_legal_terms!(context: consent_context("reaccept"),
                                     marketing: accepted?(:marketing_opt_in))
    redirect_to after_consent_path, notice: "Obrigado! Seu aceite foi registrado."
  end

  def update_optional
    kind = params[:kind].to_s
    return head(:not_found) unless UserConsent::OPTIONAL_KINDS.include?(kind)
    return redirect_to(privacy_settings_path, alert: "Indisponível no momento.") unless UserConsent.available?

    granted = ActiveModel::Type::Boolean.new.cast(params[:granted]) || false
    current_user.record_consent!(kind, granted: granted, context: consent_context("privacy_settings"), version: nil)
    # Retirar a autorização de "Quem quero conhecer" apaga o valor
    current_user.forget_interested_in! if kind == "interested_in" && !granted
    # Autorizar o segundo plano também liga a localização
    current_user.set_share_location!(true) if kind == "background_location" && granted && !current_user.sharing_location?
    message = granted ? "Autorização registrada." : "Autorização retirada."
    redirect_to privacy_settings_path(anchor: "prv-consents"), notice: message
  end

  private

  def accepted?(key)
    ActiveModel::Type::Boolean.new.cast(params.dig(:consent, key)) || false
  end

  def consent_context(source)
    { ip: request.remote_ip, user_agent: request.user_agent, source: source }
  end

  def after_consent_path
    stored_location_for(:user) || discover_3d_path
  end
end
