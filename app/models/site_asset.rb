# Foto ou vídeo enviado na Central (Editar site) para a página inicial. O arquivo vai para o
# Active Storage (Cloudinary em produção). A foto já chega recortada e comprimida pela Central;
# o vídeo é entregue pelo Cloudinary com qualidade automática (q_auto), e a página só baixa o
# vídeo quando a pessoa aperta o play (preload="none" + capa).
#
# Limites do plano gratuito do Cloudinary: imagem até 10 MB, vídeo até 100 MB. Aqui o vídeo
# fica em 50 MB para sobrar folga e carregar rápido no celular.
class SiteAsset < ApplicationRecord
  KINDS = %w[image video].freeze
  IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
  VIDEO_TYPES = %w[video/mp4].freeze
  IMAGE_MAX = 10.megabytes
  POSTER_MAX = 5.megabytes
  VIDEO_MAX = 50.megabytes
  # Telas de celular do site: 780 × 1688 (as fotos de hoje). Menor que isso fica borrado.
  SCREEN_WIDTH = 780
  SCREEN_HEIGHT = 1688
  MIN_WIDTH = 600

  has_one_attached :file
  has_one_attached :poster

  validates :kind, inclusion: { in: KINDS }
  validate :file_rules
  validate :poster_rules

  def self.available?
    table_exists?
  rescue StandardError
    false
  end

  def image?
    kind == "image"
  end

  def video?
    kind == "video"
  end

  def url
    delivery_url(file, video: video?)
  end

  def poster_url
    delivery_url(poster, video: false)
  end

  def small?
    image? && width.to_i.positive? && width.to_i < MIN_WIDTH
  end

  def as_json_for_admin
    { id: id, kind: kind, url: url, poster_url: poster_url, width: width, height: height,
      byte_size: byte_size, name: original_filename, small: small?, created_at: created_at&.iso8601 }
  end

  private

  # No Cloudinary: link direto com qualidade e formato automáticos. Fora dele (dev/teste):
  # o redirecionamento do Active Storage.
  def delivery_url(attachment, video:)
    return nil unless attachment.attached?

    if attachment.blob.service.class.name.to_s.include?("Cloudinary")
      opts = { resource_type: video ? "video" : "image", secure: true, quality: "auto" }
      video ? opts[:format] = "mp4" : opts[:fetch_format] = "auto"
      Cloudinary::Utils.cloudinary_url(attachment.key, opts)
    else
      Rails.application.routes.url_helpers.rails_blob_path(attachment, only_path: true)
    end
  rescue StandardError => e
    Rails.logger.warn("[SiteAsset] url #{id}: #{e.class}: #{e.message}")
    nil
  end

  def file_rules
    return errors.add(:file, "é obrigatório") unless file.attached?

    types, max, label = video? ? [ VIDEO_TYPES, VIDEO_MAX, "vídeo MP4" ] : [ IMAGE_TYPES, IMAGE_MAX, "foto JPG, PNG ou WebP" ]
    errors.add(:file, "precisa ser #{label}") unless types.include?(file.blob.content_type)
    errors.add(:file, "passa de #{max / 1.megabyte} MB") if file.blob.byte_size > max
  end

  def poster_rules
    return unless poster.attached?

    errors.add(:poster, "precisa ser uma imagem JPG, PNG ou WebP") unless IMAGE_TYPES.include?(poster.blob.content_type)
    errors.add(:poster, "passa de #{POSTER_MAX / 1.megabyte} MB") if poster.blob.byte_size > POSTER_MAX
  end
end
