# Voucher de parceiro (item 16 do painel do ADM 2): o Mimo pago vira um código que a pessoa
# leva à loja, em vez de saldo na carteira. Cada código vale uma vez e não dá para adivinhar.
#
#   issued    → emitido, esperando a retirada
#   redeemed  → a loja confirmou a entrega (entra no "falta pagar" do parceiro)
#   converted → venceu sem uso e virou saldo para quem recebeu
#   returned  → venceu sem uso e voltou para quem enviou
#   canceled  → Mimo estornado antes da retirada
class Voucher < ApplicationRecord
  STATUSES = %w[issued redeemed converted returned canceled].freeze
  STATUS_LABELS = { "issued" => "Para retirar", "redeemed" => "Retirado", "converted" => "Virou saldo",
                    "returned" => "Voltou para quem enviou", "canceled" => "Cancelado" }.freeze
  CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".chars.freeze # sem 0/O e 1/I
  CODE_LENGTH = 12 # 32^12 ≈ 10^18 combinações

  belongs_to :mimo_transaction
  belongs_to :mimo_item
  belongs_to :partner
  belongs_to :sender, class_name: "User", optional: true
  belongs_to :receiver, class_name: "User", optional: true
  has_one :partner_code, dependent: :nullify

  validates :code, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES }

  scope :open, -> { where(status: "issued") }
  scope :owed, -> { where(status: "redeemed", partner_paid_at: nil) }

  def self.available?
    @available = table_exists? && Partner.available? if @available.nil? || !@available
    @available
  rescue ActiveRecord::ActiveRecordError
    false
  end

  def self.generate_code
    loop do
      code = Array.new(CODE_LENGTH) { CODE_ALPHABET[SecureRandom.random_number(CODE_ALPHABET.size)] }.join
      return code unless exists?(code: code)
    end
  end

  def self.normalize(code) = code.to_s.upcase.gsub(/[^A-Z0-9]/, "")

  def issued? = status == "issued"
  def redeemed? = status == "redeemed"
  def expired? = issued? && expires_at.present? && expires_at <= Time.current
  def status_label = STATUS_LABELS[status] || status

  # "ABCD-EFGH-JKLM" para ler na tela
  def display_code = code.length == CODE_LENGTH ? code.scan(/.{1,4}/).join("-") : code
end
