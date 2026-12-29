class Admin::BaseController < ApplicationController
  layout 'admin'
  before_action :authenticate_user!
  before_action :require_admin!
  before_action :require_admin_mfa!
  before_action :require_admin_area!

  # Tela da Central a que cada tela antiga do admin pertence (item 9: papéis da equipe)
  WEB_AREA_OF = {
    "admin/withdrawals" => :wallet, "admin/coupons" => :plans, "admin/settings" => :plans,
    "admin/announcements" => :broadcast, "admin/blog_posts" => :siteedit
  }.freeze

  private

  def require_admin!
    unless current_user&.admin?
      redirect_to root_path, alert: "Acesso negado. Área restrita a administradores."
    end
  end

  # As telas antigas do admin (saques, cupons, avisos…) abrem com o login do site:
  # pedem também o código do celular, uma vez a cada 12 horas (item 8). Sem a tabela
  # do código (SQL ainda não rodou) segue só com a senha.
  def require_admin_mfa!
    return unless AdminMfaCredential.available?

    verified_at = session[:admin_mfa_at].to_i
    return if session[:admin_mfa_user] == current_user.id && verified_at > 12.hours.ago.to_i

    session[:admin_return_to] = request.fullpath if request.get?
    redirect_to admin_mfa_path
  end

  def require_admin_area!
    area = WEB_AREA_OF.fetch(controller_path, :team)
    return if AdminRoles.can?(current_user, area)

    redirect_to "/admin/index.html", alert: "Seu papel na equipe não abre esta tela."
  end
end
