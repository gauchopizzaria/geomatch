# Loja parceira dos vouchers (item 16 do painel do ADM 2). A loja entra na página /loja
# com um código de acesso próprio (só o resumo fica no banco) e só vê os vouchers dela.
class Partner < ApplicationRecord
  STATUSES = { "active" => "Ativo", "paused" => "Pausado" }.freeze

  has_many :mimo_items, dependent: :restrict_with_error
  has_many :vouchers, dependent: :restrict_with_error
  has_many :partner_codes, dependent: :delete_all

  validates :name, presence: true, length: { maximum: 80 }
  validates :status, inclusion: { in: STATUSES.keys }

  scope :active, -> { where(status: "active") }

  def self.available?
    @available = table_exists? if @available.nil? || !@available
    @available
  rescue ActiveRecord::ActiveRecordError
    false
  end

  def self.digest(code) = OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "partner:#{code.to_s.strip.upcase}")

  def self.authenticate(code)
    return nil if code.to_s.strip.length < 10

    active.find_by(access_code_digest: digest(code))
  end

  def active? = status == "active"

  # Gera um código de acesso novo (o antigo deixa de valer). Mostrado uma vez na Central.
  def rotate_access_code!
    code = SecureRandom.alphanumeric(12).upcase
    update!(access_code_digest: self.class.digest(code))
    code
  end

  # Retirados e ainda não pagos à loja
  def owed_cents = vouchers.where(status: "redeemed", partner_paid_at: nil).sum(:partner_payout_cents)
end
