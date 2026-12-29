# GET/POST /admin/verificar — código do celular para abrir as telas antigas do admin
# (item 8 do documento do painel). Quem ainda não ativou o código ativa na Central.
class Admin::MfaController < ApplicationController
  layout "admin"
  before_action :authenticate_user!
  before_action :require_admin!

  def show
    @credential = credential
  end

  def create
    @credential = credential
    return redirect_to(admin_mfa_path) unless @credential&.enabled?

    if LoginThrottle.locked?(current_user.email)
      flash.now[:alert] = LoginThrottle::LOCKED_MESSAGE
      return render :show, status: :too_many_requests
    end

    if @credential.verify!(params[:code])
      LoginThrottle.reset!(current_user.email)
      session[:admin_mfa_user] = current_user.id
      session[:admin_mfa_at] = Time.current.to_i
      redirect_to(session.delete(:admin_return_to).presence || admin_withdrawals_path)
    else
      locked = LoginThrottle.failure!(current_user.email, ip: request.remote_ip, where: "admin do site (código)")
      flash.now[:alert] = locked ? LoginThrottle::LOCKED_MESSAGE : "Código errado. Confira no aplicativo e tente de novo."
      render :show, status: :unprocessable_entity
    end
  end

  private

  def require_admin!
    redirect_to root_path, alert: "Acesso negado. Área restrita a administradores." unless current_user&.admin?
  end

  def credential
    return nil unless AdminMfaCredential.available?

    AdminMfaCredential.find_by(user_id: current_user.id)
  end
end
