# frozen_string_literal: true

class Users::RegistrationsController < Devise::RegistrationsController
  include TracksSiteVisits
  tracks_site_visits only: :new
  # Disponibiliza @from_google para a view saber se deve travar o campo de e-mail
  # e esconder os campos de senha (usuário pode defini-los depois via "Esqueci senha").
  before_action :set_google_session_flag
  before_action :normalize_phone, only: :create
  before_action -> { page_seo("Criar conta no GeoMatch", "Crie sua conta grátis no GeoMatch e veja quem está a até 300 metros de você. Proibido para menores de 18 anos.") },
                only: :new

  # POST /users — após cadastro bem-sucedido, limpa os dados do Google da sessão.
  def create
    super do |resource|
      session.delete("devise.google_data") if resource.persisted?
    end
  end

  # DELETE /users — "Encerrar conta". Antes de apagar, confere se há dinheiro a pagar
  # ou registros de outra pessoa que seriam apagados junto (AccountClosure). Com
  # bloqueio, nada é apagado: a pessoa volta ao perfil com o motivo e o que fazer.
  def destroy
    blockers = AccountClosure.blockers(resource)
    return super if blockers.empty?

    respond_to do |format|
      format.json do
        render json: { error: "account_closure_blocked",
                       blockers: blockers.map { |b| { code: b.code, message: b.message, action_path: b.action_path } } },
               status: :unprocessable_entity
      end
      format.any do
        redirect_to my_profile_path(encerrar: 1), alert: blockers.map(&:message).join(" "), status: :see_other
      end
    end
  end

  # Novos usuários vão para onboarding antes de entrar no app
  def after_sign_up_path_for(_resource)
    onboarding_path
  end

  def after_inactive_sign_up_path_for(_resource)
    onboarding_path
  end

  protected

  # Liga a exigência das caixas de aceite e da data de nascimento
  # (User#signup_consent_context) só no cadastro por este formulário — também quando
  # ele veio do Google. A origem fica gravada em user_consents.source.
  def build_resource(hash = {})
    super
    return unless action_name == "create"

    resource.signup_consent_context = {
      ip: request.remote_ip,
      user_agent: request.user_agent,
      source: signup_source
    }
  end

  private

  # Celular da tela Criar conta: o campo traz só "(71) 99999-9999" (o +55 fica fixo ao
  # lado) — grava +55 com DDD e número, só dígitos
  def normalize_phone
    phone = params.dig(:user, :phone)
    return if phone.blank?

    digits = phone.to_s.gsub(/\D/, "")
    digits = digits.delete_prefix("55") if digits.length > 11
    params[:user][:phone] = "+55#{digits}"
  end

  # Origem do aceite: Google (site ou app), app (Turbo Native) ou site
  def signup_source
    return "signup_google" if @from_google
    return "signup_app" if helpers.turbo_native_app?

    "signup_web"
  end

  def set_google_session_flag
    @from_google = session["devise.google_data"].present?
  end
end
