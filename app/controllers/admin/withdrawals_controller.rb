# Saques da carteira (Mimos) — /admin/saques.
#
# Fluxo: o usuário pede o saque (fica "Aguardando") → o admin APROVA → o
# ProcessWithdrawalJob envia o Pix:
#   - modo automático (PIX_PAYOUT_PROVIDER=inter ou mercado_pago, ligado): o banco envia
#     e, quando confirma, o saque é dado como pago sozinho (CheckPendingPayoutsJob, ou o
#     botão "Atualizar status");
#   - modo manual (padrão): o admin envia o Pix pelo app do banco para a chave
#     mostrada aqui e clica "Marcar como pago".
# Recusar devolve o valor ao saldo do usuário. "Tentar de novo" só para envio que falhou.
# "Devolver para a carteira": saque aprovado que não vai ser pago (ex.: chave inválida).
class Admin::WithdrawalsController < Admin::BaseController
  STATUS_TABS = {
    "pending"  => "Aguardando aprovação",
    "approved" => "Aprovados",
    "paid"     => "Pagos",
    "rejected" => "Recusados"
  }.freeze

  before_action :set_withdrawal, except: %i[index minimum]

  def index
    @status      = STATUS_TABS.key?(params[:status]) ? params[:status] : "pending"
    @withdrawals = WithdrawalRequest.where(status: @status).includes(:user, :processed_by)
                                    .order(created_at: (@status == "pending" ? :asc : :desc)).limit(100)
    @counts      = WithdrawalRequest.group(:status).count
    @payout_mode = payout_mode
    @provider_label = PixPayoutService.provider_label
    @provider_balance_cents = PixPayoutService.provider_balance_cents if @payout_mode.in?(%i[automatic test])
    @approved_total_cents = WithdrawalRequest.where(status: "approved").sum(:amount_cents)
    @minimum_cents = WithdrawalService.minimum_amount_cents
  end

  # Valor mínimo que o usuário pode sacar. Vale na hora para novos pedidos (página de
  # saque, texto "Como funcionam os Mimos?" e validação); pedidos já feitos não mudam.
  def minimum
    cents = self.class.parse_brl_cents(params[:minimum])
    if cents.nil? || cents <= 0
      return redirect_back_to_list alert: "Informe um valor mínimo de saque maior que zero (ex.: 5,00 ou 300,00)."
    end
    if cents > WithdrawalService::MINIMUM_CAP_CENTS
      return redirect_back_to_list alert: "O mínimo de saque não pode passar de #{Money.new(WithdrawalService::MINIMUM_CAP_CENTS, 'BRL').format}."
    end

    before = WithdrawalService.minimum_amount_cents
    AppConfig.update_mimo_settings!(min_withdrawal_cents: cents)
    Rails.logger.info "[Admin::Withdrawals] #{current_user.id} mudou o saque mínimo de #{before} para #{cents} centavos"
    redirect_back_to_list notice: "Saque mínimo agora é #{Money.new(cents, 'BRL').format}."
  end

  # "5" → 500, "5,50" → 550, "300,00" → 30000, "1.000,50" → 100050, "R$ 10" → 1000
  def self.parse_brl_cents(raw)
    text = raw.to_s.gsub(/[^\d,.]/, "")
    return nil if text.empty?

    text = text.delete(".").tr(",", ".") if text.include?(",")
    text = text.delete(".") if text.count(".") > 1 || text =~ /\.\d{3}\z/
    (BigDecimal(text) * 100).round.to_i
  rescue ArgumentError
    nil
  end

  def approve
    WithdrawalService.approve!(@withdrawal, admin: current_user)
    redirect_back_to_list notice: automatic? ? "Saque aprovado. O Pix está sendo enviado pelo #{PixPayoutService.provider_label}." :
                                               "Saque aprovado. Envie o Pix para a chave do usuário e depois clique em Marcar como pago."
  end

  def reject
    WithdrawalService.reject!(@withdrawal, admin: current_user, reason: params[:reason].presence)
    redirect_back_to_list notice: "Saque recusado. #{@withdrawal.amount.format} voltaram para o saldo do usuário."
  end

  # Modo manual: o admin já enviou o Pix por fora
  def mark_paid
    if @withdrawal.payout_in_flight?
      return redirect_back_to_list alert: "Este Pix está com o #{PixPayoutService.provider_label}. Use Atualizar status — ele dá baixa sozinho quando confirmar."
    end

    WithdrawalService.mark_paid!(@withdrawal, admin: current_user)
    redirect_back_to_list notice: "Saque marcado como pago."
  end

  # Modo automático: pergunta ao banco agora (sem esperar os 10 minutos)
  def refresh
    label = PixPayoutService.provider_label
    result = PixPayoutService.call(@withdrawal)
    if result.succeeded? && @withdrawal.reload.approved?
      WithdrawalService.mark_paid!(@withdrawal, admin: current_user)
      redirect_back_to_list notice: "O #{label} confirmou: Pix enviado. Saque marcado como pago."
    elsif result.failed?
      redirect_back_to_list alert: "O envio falhou: #{result.error}"
    elsif result.error.present?
      redirect_back_to_list alert: result.error
    elsif @withdrawal.reload.awaiting_bank_approval?
      redirect_back_to_list notice: "O Pix está esperando aprovação no Internet Banking do #{label} (Aprovar > Gestão de Aprovações)."
    else
      redirect_back_to_list notice: "O #{label} ainda está processando este Pix."
    end
  end

  def retry_payout
    PixPayoutService.retry!(@withdrawal)
    redirect_back_to_list notice: "Novo envio do Pix iniciado."
  end

  # Saque aprovado que não vai ser pago (chave inválida, de outra pessoa, envio falhou):
  # o valor volta para o saldo do usuário e ele recebe um aviso.
  def return_to_wallet
    WithdrawalService.return_to_wallet!(@withdrawal, admin: current_user, reason: params[:reason].presence)
    redirect_back_to_list notice: "#{@withdrawal.amount.format} voltaram para a carteira de #{@withdrawal.user.display_name}."
  rescue WithdrawalService::InvalidStateError => e
    redirect_back_to_list alert: "Não deu para devolver: #{e.message}."
  end

  private

  def set_withdrawal
    @withdrawal = WithdrawalRequest.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    redirect_to admin_withdrawals_path, alert: "Saque não encontrado."
  end

  def redirect_back_to_list(flash_options)
    redirect_to admin_withdrawals_path(status: params[:tab].presence || @withdrawal&.status), **flash_options
  end

  def automatic?
    payout_mode == :automatic
  end

  def payout_mode
    PixPayoutService.mode
  end

  # Erros de regra (estado mudou, retry inválido) voltam como aviso na lista
  rescue_from WithdrawalService::InvalidStateError, ArgumentError do |e|
    redirect_back_to_list alert: e.message.upcase_first
  end
end
