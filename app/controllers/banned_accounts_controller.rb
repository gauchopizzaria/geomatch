# GET /conta/suspensa — aviso para a conta banida (item 10 do documento do painel):
# motivo, saldo e prazo de 48 horas para sacar. Toda página leva aqui enquanto a
# conta estiver banida (ApplicationController#restrict_banned_account!).
class BannedAccountsController < ApplicationController
  before_action :authenticate_user!

  def show
    return redirect_to(root_path) unless current_user.banned?

    @hide_sidebar = true
    @reason       = current_user.ban_reason
    @balance      = current_user.ban_balance_cents
    @deadline     = current_user.ban_withdraw_deadline
    @can_withdraw = current_user.ban_withdraw_window?
    flash.delete(:notice)
  end
end
