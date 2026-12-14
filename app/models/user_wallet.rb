class UserWallet < ApplicationRecord
  belongs_to :user

  has_many :wallet_reconciliations, dependent: :destroy

  monetize :balance_cents
  monetize :pending_withdrawal_cents
  monetize :lifetime_earned_cents
  monetize :lifetime_withdrawn_cents

  # Quem recebe os saques: nome completo e CPF informados no 1º saque. Depois disso
  # ficam travados (só o suporte troca) — o admin confere no app do Inter, antes de
  # aprovar o Pix, se o nome de quem recebe é este.
  encrypts :payout_holder_cpf

  def payout_identity?
    payout_holder_name.present? && payout_holder_cpf.present?
  end

  validates :user_id, uniqueness: true
  validates :balance_cents,             presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :pending_withdrawal_cents,  presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :lifetime_earned_cents,     presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :lifetime_withdrawn_cents,  presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # Não é possível ter mais saldo bloqueado em saques do que o saldo total da carteira.
  validate :pending_withdrawal_cannot_exceed_balance

  PIX_KEY_TYPES = %w[cpf cnpj email phone random].freeze

  # "Recebeu um mimo? O valor entra na sua carteira e fica disponível para saque 2 dias
  # após o recebimento." Dá para usar no app na hora (enviar mimos); sacar, só depois.
  RECEIVED_MIMO_HOLD = 2.days
  validates :pix_key_type, inclusion: { in: PIX_KEY_TYPES }, allow_nil: true

  # Saldo realmente livre para uma nova solicitação de saque
  # (o que já está reservado em withdrawal_requests pendentes não conta de novo).
  def available_balance_cents
    balance_cents - pending_withdrawal_cents
  end

  # Mimos recebidos nos últimos 2 dias: ainda não podem ser sacados
  def on_hold_cents
    received = user.mimo_transactions_received.completed
                   .where(created_at: RECEIVED_MIMO_HOLD.ago..)
                   .sum(:receiver_value_cents)
    received.clamp(0, [ available_balance_cents, 0 ].max)
  end

  # O que dá para pedir num saque agora
  def withdrawable_cents
    [ available_balance_cents - on_hold_cents, 0 ].max
  end

  private

  def pending_withdrawal_cannot_exceed_balance
    return if pending_withdrawal_cents.nil? || balance_cents.nil?

    if pending_withdrawal_cents > balance_cents
      errors.add(:pending_withdrawal_cents, "não pode ser maior que o saldo da carteira")
    end
  end
end
