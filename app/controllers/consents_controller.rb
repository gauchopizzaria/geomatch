# Aceites e autorizações (LGPD) de quem já tem conta.
#
#   GET  /aceite                          → tela de novo aceite (Termos e Política na versão atual)
#                                           e, para conta antiga com "Quero conhecer" salvo sem
#                                           autorização, a pergunta dessa autorização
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
    load_pending
    return redirect_to(after_consent_path) unless @legal_pending || @interest_pending

    @marketing_granted = current_user.consent_granted?("marketing")
  end

  def create
    load_pending
    return redirect_to(after_consent_path) unless UserConsent.available?

    interest = params.dig(:consent, :interested_in).to_s # "1" autoriza, "0" não autoriza
    errors = []
    errors << "marque as duas caixas obrigatórias" if @legal_pending && !(accepted?(:terms_of_use) && accepted?(:data_policy))
    errors << "responda sobre \"Quero conhecer\"" if @interest_pending && !%w[0 1].include?(interest)
    if errors.any?
      @marketing_granted = accepted?(:marketing_opt_in)
      @error = "Para continuar, #{errors.to_sentence(last_word_connector: ' e ', two_words_connector: ' e ')}."
      return render :show, status: :unprocessable_entity
    end

    if @legal_pending
      current_user.accept_legal_terms!(context: consent_context("reaccept"), marketing: accepted?(:marketing_opt_in))
    end
    if @interest_pending
      granted = interest == "1"
      current_user.record_consent!("interested_in", granted: granted, context: consent_context("reaccept"), version: nil)
      current_user.forget_interested_in! unless granted # sem autorização: vira "Prefiro não informar"
    end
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

  def load_pending
    @hide_sidebar     = true # a barra do app só levaria de volta a /aceite
    @legal_pending    = !current_user.accepted_current_legal_terms?
    @interest_pending = current_user.interested_in_consent_pending?
  end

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
