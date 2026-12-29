# /cupom/CODIGO — ativar um cupom pelo site (item 15 do painel do ADM 2). Vale para
# qualquer celular. Sem login, o código fica guardado na sessão (session[:pending_coupon])
# enquanto a pessoa entra ou cria a conta, e ela volta para cá ao terminar o cadastro
# (ApplicationController#resume_pending_coupon!). O código não se perde no caminho.
class CouponPagesController < ApplicationController
  skip_before_action :require_onboarding!, raise: false
  before_action :authenticate_user!, only: :activate

  rate_limit to: 20, within: 1.minute, by: -> { request.remote_ip }, only: :activate,
             with: -> { redirect_to coupon_page_path(params[:code]), alert: "Muitas tentativas. Espere um minuto." }

  def show
    @code = params[:code].to_s.strip.upcase.first(40)
    @coupon = Coupon.find_by(code: @code)
    @plan = @coupon&.granted_plan
    @usable = @coupon&.available? && (@coupon.expires_at.nil? || @coupon.expires_at.future?)
    @ios_app = ios_app?
    session[:pending_coupon] = @code if @usable && !user_signed_in?
    session.delete(:pending_coupon) if user_signed_in?
  end

  def activate
    session.delete(:pending_coupon)
    return redirect_to(coupon_page_path(params[:code])) if ios_app?

    result = CouponActivation.call(current_user, params[:code])
    if result[:success]
      redirect_to my_profile_path, notice: result[:message]
    else
      redirect_to coupon_page_path(params[:code]), alert: result[:message]
    end
  end

  private

  # Regra 3.1.1 da Apple: o app do iPhone não libera recursos com código próprio.
  # A ativação é no navegador.
  def ios_app?
    helpers.turbo_native_app? && request.user_agent.to_s.match?(/iPhone|iPad|iOS/i)
  end
end
