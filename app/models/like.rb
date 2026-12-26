# Um "oi" (is_like true/nil) ou uma recusa — "Pular" (is_like false). A tabela continua
# likes: as telas falam em oi e conexão, o banco e as rotas ainda em like e match.
#
# O oi vale OI_DURATION (24 horas): se a outra pessoa também der oi nesse tempo, vocês se
# conectam (Match). Oi vencido sem conexão some das abas de Conexões, o perfil volta ao
# Início e aceita um oi novo (LikesController#create apaga o vencido). Oi que virou
# conexão fica com expires_at vazio. Sem a coluna (migration AddOiExpiryAndConnectionPlace
# não aplicada) o oi não vence — como a curtida de antes.
class Like < ApplicationRecord
  # Curtir pelo mapa (/discover_3d — like_toggle_controller.js) pode ser desfeito por um
  # tempo: um novo toque dentro desta janela desfaz o oi (LikesController#destroy).
  # Passado o tempo, o oi fica valendo. Ajustável com LIKE_UNDO_SECONDS.
  UNDO_WINDOW = ENV.fetch("LIKE_UNDO_SECONDS", 8).to_i.seconds

  OI_DURATION = 24.hours

  belongs_to :liker, class_name: "User"
  belongs_to :liked, class_name: "User"

  validates :liker_id, uniqueness: { scope: :liked_id }

  # Oi, vencido ou não (a recusa — is_like false — não é oi)
  scope :positive, -> { where(is_like: [ true, nil ]) }
  scope :rejections, -> { where(is_like: false) }

  # Oi que ainda vale
  scope :active, lambda {
    next positive unless expiry?

    positive.where("likes.expires_at IS NULL OR likes.expires_at > ?", Time.current)
  }

  # Oi que passou das 24 horas
  scope :expired, lambda {
    next none unless expiry?

    positive.where("likes.expires_at IS NOT NULL AND likes.expires_at <= ?", Time.current)
  }

  before_create :set_expiry

  def self.expiry?
    column_names.include?("expires_at")
  end

  def oi?
    is_like != false
  end

  def expired?(now = Time.current)
    oi? && has_attribute?(:expires_at) && expires_at.present? && expires_at <= now
  end

  # Tempo que falta para o oi vencer, em segundos (nil = não vence)
  def seconds_left(now = Time.current)
    return nil unless oi? && has_attribute?(:expires_at) && expires_at

    [ (expires_at - now).ceil, 0 ].max
  end

  # Virou conexão: o oi não vence mais
  def keep_forever!
    update_columns(expires_at: nil) if has_attribute?(:expires_at) && expires_at
  end

  # Segundos que ainda restam para desfazer (0 = já vale)
  def undo_seconds_left(now = Time.current)
    left = (created_at + UNDO_WINDOW - now).ceil
    left.positive? ? left : 0
  end

  def undoable?
    undo_seconds_left.positive?
  end

  private

  def set_expiry
    return unless has_attribute?(:expires_at) && oi?

    self.expires_at ||= OI_DURATION.from_now
  end
end
