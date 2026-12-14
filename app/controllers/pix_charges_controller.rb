# Tela de pagamento por Pix (cobrança do Banco Inter — PixChargeService):
#   GET /pix/:token          — QR Code + copia e cola + "Pagar com cartão"
#   GET /pix/:token/status   — JSON { state, redirect_url } (a tela consulta a cada 5s)
#   GET /pix/:token/cartao   — vai para o checkout do Mercado Pago do mesmo pagamento
#
# :token é o link assinado do Payment (Payment#pix_token), então a tela abre sem
# login: o app Android abre o checkout_url no navegador, sem a sessão do app. Quem
# tem o link só consegue ver o QR Code e pagar.
class PixChargesController < ApplicationController
  before_action :set_payment

  # Para onde vai depois de pago (os mesmos destinos do checkout do Mercado Pago)
  SUCCESS_PATHS = {
    "wallet_deposit"  => "/carteira?deposito=success",
    "mimo_purchase"   => "/meu-perfil?mimo=success",
    "one_off_message" => "/meu-perfil?payment=success"
  }.freeze

  TITLES = {
    "wallet_deposit"  => "Adicionar saldo",
    "mimo_purchase"   => "Pagar o Mimo",
    "one_off_message" => "Mensagem avulsa"
  }.freeze

  def show
    @hide_sidebar = true
    @hide_layout_footer = true
    @state = PixChargeService.sync!(@payment)
    @amount_cents = amount_cents
    @title = TITLES.fetch(@payment.payment_type, "Pagar com Pix")
    @success_path = success_path
    @card_available = @payment.mercado_pago_checkout_url.present?
    @qr_svg = qr_svg(@payment.pix_copy_paste) if @state == :waiting
  end

  def status
    state = PixChargeService.sync!(@payment)
    response.headers["Cache-Control"] = "no-store"
    render json: { state: state, redirect_url: (success_path if state == :paid) }
  end

  def card
    url = @payment.mercado_pago_checkout_url
    return redirect_to(pix_charge_path(params[:token]), alert: "Pagamento com cartão indisponível agora.") if url.blank?

    redirect_to url, allow_other_host: true
  end

  private

  def set_payment
    @payment = Payment.find_by_pix_token(params[:token])
    return if @payment&.pix_charge?

    respond_to do |format|
      format.json { render json: { error: "link de pagamento inválido ou vencido" }, status: :not_found }
      format.any  { render "pix_charges/invalid", status: :not_found, formats: :html }
    end
  end

  def success_path
    SUCCESS_PATHS.fetch(@payment.payment_type, "/meu-perfil")
  end

  def amount_cents
    case @payment.payment_type
    when "wallet_deposit" then @payment.deposit_amount_cents.to_i
    when "mimo_purchase"  then @payment.mimo_transaction&.price_cents.to_i
    else
      value = @payment.provider_payload.is_a?(Hash) ? @payment.provider_payload.dig("valor", "original") : nil
      value.present? ? (BigDecimal(value.to_s) * 100).round.to_i : 0
    end
  end

  def qr_svg(payload)
    RQRCode::QRCode.new(payload.to_s, level: :m)
                  .as_svg(module_size: 6, standalone: true, use_path: true, viewbox: true,
                          color: "1c1b1f", shape_rendering: "crispEdges")
                  .html_safe # gerado aqui a partir do copia e cola; não tem entrada do usuário
  end
end
