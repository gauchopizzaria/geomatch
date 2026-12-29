# Página da loja parceira (item 16 do documento do painel do ADM 2): /loja
# A loja entra com o código de acesso que o dono gerou na Central (Parceiros e vouchers),
# lê o QR Code do voucher (ou digita o código), vê o produto e confirma a entrega.
# Só vê os vouchers dela. Não usa conta de pessoa do GeoMatch: fica em session[:partner_id].
class PartnerStoreController < ApplicationController
  skip_before_action :require_onboarding!, raise: false
  skip_before_action :require_current_legal_consent!, raise: false
  skip_before_action :resume_pending_coupon!, raise: false
  before_action :require_vouchers!
  before_action :require_partner!, only: %i[show lookup redeem]

  layout false

  rate_limit to: 10, within: 5.minutes, by: -> { request.remote_ip }, only: :login,
             with: -> { redirect_to partner_store_path, alert: "Muitas tentativas. Espere alguns minutos." }
  rate_limit to: 60, within: 1.minute, by: -> { session[:partner_id] || request.remote_ip }, only: %i[lookup redeem],
             with: -> { render json: { error: "Muitas leituras seguidas. Espere um minuto." }, status: :too_many_requests }

  def show
    @recent = @partner.vouchers.where(status: "redeemed").order(redeemed_at: :desc).limit(10).includes(:mimo_item)
  end

  def login
    partner = Partner.authenticate(params[:access_code])
    if partner
      reset_session
      session[:partner_id] = partner.id
      redirect_to partner_store_path
    else
      redirect_to partner_store_path, alert: "Código de acesso inválido."
    end
  end

  def logout
    session.delete(:partner_id)
    redirect_to partner_store_path
  end

  def lookup
    result = VoucherRules.lookup(@partner, params[:code])
    return render(json: { error: result[:error] }, status: :not_found) unless result[:ok]

    render json: voucher_json(result[:voucher])
  end

  def redeem
    result = VoucherRules.redeem!(@partner, params[:code])
    if result[:ok]
      render json: voucher_json(result[:voucher]).merge(message: "Entrega confirmada.")
    else
      render json: { error: result[:error] }.merge(result[:voucher] ? voucher_json(result[:voucher]) : {}), status: :unprocessable_entity
    end
  end

  private

  def require_vouchers!
    return if VoucherRules.available?

    render plain: "Página indisponível.", status: :not_found
  end

  def require_partner!
    @partner = Partner.active.find_by(id: session[:partner_id])
    return if @partner

    session.delete(:partner_id)
    request.format.json? ? render(json: { error: "Entre de novo." }, status: :unauthorized) : render(:login)
  end

  # Só o necessário para entregar: produto, primeiro nome, situação e validade
  def voucher_json(voucher)
    item = voucher.mimo_item
    { code: voucher.display_code, product: item.name, photo_url: item.photo_url, icon: item.icon,
      receiver: voucher.receiver&.display_name.to_s.split.first, status: voucher.status, status_label: voucher.status_label,
      can_redeem: voucher.issued? && !voucher.expired?,
      expires_at: voucher.expires_at && I18n.l(voucher.expires_at.to_date, format: "%d/%m/%Y"),
      redeemed_at: voucher.redeemed_at && I18n.l(voucher.redeemed_at, format: "%d/%m/%Y %H:%M") }
  end
end
