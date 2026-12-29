# Anúncio (item 17 do documento do painel do ADM 2). O dono sobe na Central — tela
# "Anúncios", grupo Receita — e escolhe onde aparece, para quais planos, cidade, idade e
# datas. Quem decide QUANDO um anúncio entra é o AdSlot.
#
#   placement "home"  → Início, no lugar de uma pessoa (1 a cada 13 passadas, até 3 a cada 5 h)
#   placement "mimos" → topo do catálogo de Mimos (fixo, não conta nos 3 do Início)
#
# Botões: só os preenchidos aparecem. O primeiro da ordem site → Instagram → WhatsApp fica
# em destaque (e é o link do botão dourado redondo do Início). "Mandar para a pessoa" só
# existe nos Mimos e só quando marcado na Central (share_button).
# Mídia: imagem ou vídeo curto de até 90 segundos (documento "Lógica dos anúncios", item 4). A marca só recebe números
# (vezes que apareceu e toques por botão), nunca dados de quem viu.
class Ad < ApplicationRecord
  PLACEMENTS = { "home" => "Início", "mimos" => "Mimos" }.freeze
  PLAN_CODES = %w[free plus gold].freeze
  BUTTONS = %w[site instagram whatsapp].freeze
  CLICK_KEYS = %w[site instagram whatsapp share].freeze
  MAX_VIDEO_SECONDS = 90
  MAX_IMAGE_BYTES = 8.megabytes
  # Cloudinary grátis aceita vídeo até 100 MB; 90 s em 720p ficam bem abaixo disso
  MAX_VIDEO_BYTES = 95.megabytes
  # Escrito no campo Cidade querendo dizer "sem filtro" (o campo pede vazio para todas)
  ALL_CITIES = [ "todas", "todas as cidades", "todos", "todo", "qualquer", "qualquer cidade", "brasil", "*", "-" ].freeze

  has_one_attached :media

  before_validation :normalize_fields

  validates :brand, presence: true, length: { maximum: 60 }
  validates :title, presence: true, length: { maximum: 80 }
  validates :phrase, length: { maximum: 160 }
  validates :highlight, :site_label, length: { maximum: 60 }
  validates :footer_notice, length: { maximum: 200 }
  validates :placement, inclusion: { in: PLACEMENTS.keys }
  validate :site_url_is_https
  validate :instagram_is_handle
  validate :whatsapp_has_area_code
  validate :plans_known
  validate :ages_make_sense
  validate :dates_make_sense
  validate :media_fits

  scope :not_archived, -> { where(archived_at: nil) }
  scope :live, lambda {
    now = Time.current
    not_archived.where(active: true)
                .where("starts_at IS NULL OR starts_at <= ?", now)
                .where("ends_at IS NULL OR ends_at > ?", now)
  }

  def self.available?
    @available = table_exists? if @available.nil? || !@available
    @available
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # Os anúncios no ar para esta pessoa, neste lugar
  def self.for(user, placement)
    live.where(placement: placement).with_attached_media.to_a.select { |ad| ad.media.attached? && ad.targets?(user) }
  end

  def targets?(user) = target_misses(user).empty?

  # Por que o público deste anúncio não inclui a pessoa (vazio = inclui). Também mostrado no
  # "Por que não aparece?" da Central.
  def target_misses(user)
    misses = []
    code = user.effective_plan&.code.presence || "free"
    code = "free" unless PLAN_CODES.include?(code)
    misses << "não é para o plano #{code.capitalize}" unless Array(plan_codes).include?(code)
    if city_filter && city_filter.casecmp(user.city.to_s.strip) != 0
      misses << "é só para #{city_filter} e a pessoa está em #{user.city.presence || 'cidade não informada'}"
    end

    age = user.age
    if (min_age.present? || max_age.present?) && age.nil?
      misses << "tem faixa de idade e a pessoa não tem data de nascimento"
    elsif (min_age.present? && age < min_age) || (max_age.present? && age > max_age)
      misses << "é para #{min_age || 18} a #{max_age || 99} anos e a pessoa tem #{age}"
    end
    misses
  end

  # [{ key:, label:, url: }] na ordem do destaque (site, Instagram, WhatsApp)
  def buttons
    list = []
    list << { key: "site", label: site_label.presence || "Ver oferta", url: site_url } if site_url.present?
    list << { key: "instagram", label: "Instagram", url: "https://instagram.com/#{instagram}" } if instagram.present?
    list << { key: "whatsapp", label: "WhatsApp", url: "https://wa.me/#{whatsapp}" } if whatsapp.present?
    list
  end

  def highlight_button = buttons.first

  # "Mandar p/ Fulano": só nos Mimos e só se marcado. Sem a coluna (SQL de 20261229200000
  # ainda não rodado), fica como era antes: aparece nos Mimos.
  def offers_share?
    return false unless placement == "mimos"

    has_attribute?(:share_button) ? self[:share_button] == true : true
  end

  # Cidade do público (nil = todas). "todas", "Brasil"… valem como vazio, também nos
  # anúncios gravados antes dessa regra.
  def city_filter
    value = city.to_s.strip
    value.blank? || ALL_CITIES.include?(value.downcase) ? nil : value
  end

  def video? = media_kind == "video"

  # Capa do vídeo: o 1º quadro em JPG, gerado pelo Cloudinary. Fora dele (dev/teste), sem capa.
  def video_poster_url
    return nil unless video? && media.attached? && media.blob.service.class.name.to_s.include?("Cloudinary")

    Cloudinary::Utils.cloudinary_url(media.key, resource_type: "video", format: "jpg", start_offset: 0, secure: true)
  rescue StandardError => e
    Rails.logger.warn("[Ad] capa do vídeo #{id}: #{e.class}: #{e.message}")
    nil
  end

  def status
    return "removed" if archived_at
    return "paused" unless active
    return "scheduled" if starts_at&.future?
    return "ended" if ends_at && ends_at <= Time.current

    "live"
  end

  def clicks
    CLICK_KEYS.index_with { |key| self["#{key}_clicks"].to_i }
  end

  def record_click!(key)
    return unless CLICK_KEYS.include?(key.to_s)

    self.class.update_counters(id, "#{key}_clicks": 1)
  end

  def record_impression!
    self.class.update_counters(id, impressions_count: 1)
  end

  private

  def normalize_fields
    %i[brand title phrase highlight site_url site_label instagram whatsapp footer_notice city].each do |field|
      self[field] = self[field].to_s.strip.presence
    end
    self.instagram = instagram.to_s.sub(%r{\A(https?://)?(www\.)?instagram\.com/}i, "").delete_prefix("@").delete_suffix("/").presence
    digits = whatsapp.to_s.gsub(/\D/, "")
    digits = "55#{digits}" if digits.length.between?(10, 11)
    self.whatsapp = digits.presence
    self.city = city_filter
    self.plan_codes = Array(plan_codes).map(&:to_s) & PLAN_CODES
  end

  def site_url_is_https
    return if site_url.blank?

    uri = URI.parse(site_url)
    errors.add(:base, "Site: use um endereço que comece com https://") unless uri.is_a?(URI::HTTPS) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(:base, "Site: endereço inválido.")
  end

  def instagram_is_handle
    return if instagram.blank? || instagram.match?(/\A[A-Za-z0-9._]{1,30}\z/)

    errors.add(:base, "Instagram: escreva só o nome do perfil, como @barzinho.")
  end

  def whatsapp_has_area_code
    return if whatsapp.blank? || whatsapp.match?(/\A55\d{10,11}\z/)

    errors.add(:base, "WhatsApp: escreva o número com DDD, como (73) 99999-0000.")
  end

  def plans_known
    errors.add(:base, "Escolha pelo menos um plano.") if Array(plan_codes).empty?
  end

  def ages_make_sense
    errors.add(:base, "Idade: de 18 para cima.") if [ min_age, max_age ].compact.any? { |age| age < 18 || age > 99 }
    errors.add(:base, "Idade: a mínima é maior que a máxima.") if min_age && max_age && min_age > max_age
  end

  def dates_make_sense
    errors.add(:base, "Datas: o fim vem antes do início.") if starts_at && ends_at && ends_at <= starts_at
  end

  def media_fits
    errors.add(:base, "Vídeo: até #{MAX_VIDEO_SECONDS} segundos.") if video? && video_seconds.to_i > MAX_VIDEO_SECONDS
    return errors.add(:base, "Envie a imagem ou o vídeo do anúncio.") unless media.attached?

    duration = media.blob.metadata["duration"].to_f
    errors.add(:base, "Vídeo: até #{MAX_VIDEO_SECONDS} segundos.") if duration > MAX_VIDEO_SECONDS + 0.5

    type = media.blob.content_type.to_s
    if type.start_with?("video/")
      errors.add(:base, "Vídeo grande demais (até #{MAX_VIDEO_BYTES / 1.megabyte} MB).") if media.blob.byte_size > MAX_VIDEO_BYTES
    elsif type.start_with?("image/")
      errors.add(:base, "Imagem grande demais (até #{MAX_IMAGE_BYTES / 1.megabyte} MB).") if media.blob.byte_size > MAX_IMAGE_BYTES
    else
      errors.add(:base, "Envie uma imagem ou um vídeo.")
    end
  end
end
