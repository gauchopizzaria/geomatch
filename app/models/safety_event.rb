# Uso da Central de Segurança (compartilhar localização / Modo Pânico). Só o fato de ter
# usado, sem destinatário nem conteúdo — alimenta a tela Segurança da Central de admin.
class SafetyEvent < ApplicationRecord
  KINDS = %w[share_location panic].freeze

  belongs_to :user
  belongs_to :followed_up_by, class_name: "User", optional: true

  validates :kind, inclusion: { in: KINDS }

  scope :panic,  -> { where(kind: "panic") }
  scope :shares, -> { where(kind: "share_location") }
end
