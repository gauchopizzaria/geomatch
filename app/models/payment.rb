class Payment < ApplicationRecord
  include PaymentStateMachine

  belongs_to :plan, optional: true
  belongs_to :user
  belongs_to :subscription, optional: true

  enum :payment_type, {
    plan_purchase:  'plan_purchase',
    one_off_message: 'one_off_message',
    admin_grant:    'admin_grant',       # Cortesia / ajuste manual pelo administrador
    mimo_purchase:  'mimo_purchase',     # Compra de um Mimo (presente virtual) para outro usuário
    wallet_deposit: 'wallet_deposit',    # Adicionar saldo à própria UserWallet (ver WalletDepositService)
    subscription_charge: 'subscription_charge' # Cobrança mensal automática de uma Subscription (cartão de crédito)
  }

  # Nome próprio (não "amount") para não colidir com o método #amount abaixo,
  # que já é a fonte de verdade para plan_purchase/admin_grant.
  monetize :deposit_amount_cents, as: "deposit_amount", allow_nil: true

  # dependent: :nullify — o Payment é o registro financeiro "mestre" da cobrança;
  # nunca deve ser destruído em cascata a partir da limpeza de uma MimoTransaction.
  has_one :mimo_transaction, dependent: :nullify

  # Onde a pessoa paga. Com cobrança Pix do Inter (PixChargeService), é a nossa tela
  # /pix/:token (QR Code + "Pagar com cartão", que leva ao checkout do MP); senão,
  # o checkout do Mercado Pago, como sempre foi.
  def checkout_url
    return mercado_pago_checkout_url unless pix_charge?

    Rails.application.routes.url_helpers.pix_charge_url(pix_token, **self.class.url_options)
  end

  def pix_charge?
    pix_txid.present? && pix_copy_paste.present?
  end

  PIX_TOKEN_PURPOSE = :pix_charge

  # Link assinado da tela do Pix: abre sem login (o app Android abre o checkout no
  # navegador, sem a sessão). É assinado (não dá para forjar nem trocar de Payment)
  # e vence em 7 dias; quem tem o link só vê o valor e o QR Code.
  def pix_token
    signed_id(purpose: PIX_TOKEN_PURPOSE, expires_in: 7.days)
  end

  def self.find_by_pix_token(token)
    find_signed(token.to_s, purpose: PIX_TOKEN_PURPOSE)
  end

  def self.url_options
    base = ENV["APP_BASE_URL"].presence
    return { host: Rails.application.routes.default_url_options[:host].presence || "localhost" } if base.blank?

    uri = URI.parse(base)
    { host: uri.host, protocol: uri.scheme, port: (uri.port unless [ 80, 443 ].include?(uri.port)) }.compact
  rescue URI::InvalidURIError
    { host: base }
  end

  scope :latest_first,          -> { order(created_at: :desc) }
  scope :approved,              -> { where(state: 'approved') }

  def amount
    plan&.price
  end

  def apply_premium!(fallback_days: 30)
    effective_days = plan.duration_days.presence || fallback_days

    now = Time.current
    base = [user.premium_until, now].compact.max
    user.update!(premium_until: base + effective_days.days)
  end
end


