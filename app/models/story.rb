# Story: foto ou vídeo curto publicado perto de onde a pessoa está (StoriesController).
#
# Privacidade: a posição de onde o story foi publicado fica guardada (latitude/longitude)
# só para achar os stories próximos — NUNCA vai para outros usuários. O as_json é uma
# lista fechada de campos (antes chamava super e devolvia todas as colunas, com a
# coordenada exata, a quem estava a até 50 km).
class Story < ApplicationRecord
  belongs_to :user

  has_one_attached :media

  # Tipos e tamanhos aceitos no envio
  IMAGE_TYPES = %w[image/jpeg image/png image/webp image/heic image/heif].freeze
  VIDEO_TYPES = %w[video/mp4 video/quicktime video/webm].freeze
  MAX_IMAGE_SIZE = 15.megabytes
  MAX_VIDEO_SIZE = 50.megabytes

  # Quanto tempo o story (e o arquivo) fica guardado depois de publicado — ele some da
  # tela em `stories_hours` (Central), mas o registro ficava para sempre. Ajuste com
  # STORY_RETENTION_DAYS. Limpeza: PurgeOldStoriesJob (diária) / bin/rails stories:purge.
  def self.retention_days
    days = ENV["STORY_RETENTION_DAYS"].to_i
    days.positive? ? days : 30
  end

  scope :expired_for_retention, -> { where(created_at: ...retention_days.days.ago) }

  validates :media, presence: true
  validate :media_type_and_size

  # Só para o scope `near` do Geocoder (busca por raio). Sem bloco nem callback: a tabela
  # não tem city/country, e o reverse geocode a cada story chamava o Nominatim à toa.
  reverse_geocoded_by :latitude, :longitude

  scope :nearby, ->(lat, lng, radius = 50) {
    near([ lat, lng ], radius, units: :km)
  }

  # Campos que outros usuários podem ver. Nunca latitude, longitude, distance nem bearing.
  def as_json(_options = {})
    first_name = user&.first_name
    {
      "id" => id,
      "caption" => caption,
      "created_at" => created_at,
      "user_id" => user_id,
      "user_name" => first_name,       # stories.js mostra este nome
      "user_first_name" => first_name,
      "user_avatar_url" => user&.avatar_url,
      "media_url" => media.attached? ? Rails.application.routes.url_helpers.rails_blob_url(media, only_path: true) : nil,
      "media_type" => media.attached? ? media.content_type.to_s.split("/").first : nil
    }
  end

  private

  def media_type_and_size
    return unless media.attached?

    type = media.content_type.to_s
    if IMAGE_TYPES.include?(type)
      errors.add(:media, "é grande demais (máximo de #{MAX_IMAGE_SIZE / 1.megabyte} MB para fotos)") if media.byte_size > MAX_IMAGE_SIZE
    elsif VIDEO_TYPES.include?(type)
      errors.add(:media, "é grande demais (máximo de #{MAX_VIDEO_SIZE / 1.megabyte} MB para vídeos)") if media.byte_size > MAX_VIDEO_SIZE
    else
      errors.add(:media, "precisa ser uma foto (JPG, PNG, WebP, HEIC) ou um vídeo (MP4, MOV, WebM)")
    end
  end
end
