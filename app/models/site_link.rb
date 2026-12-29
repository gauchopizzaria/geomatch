# Link de divulgação com nome ("Outdoor Salvador", "Bio do Instagram"), criado na tela
# Visitas da Central. geomatchbr.com.br/l/<slug> leva para a página escolhida com uma
# marca (utm_campaign = slug) e a visita fica ligada ao link (SiteVisits).
class SiteLink < ApplicationRecord
  KINDS = {
    "outdoor"   => "Outdoor ou cartaz",
    "instagram" => "Instagram",
    "anuncio"   => "Anúncio pago",
    "evento"    => "Evento ou parceiro",
    "whatsapp"  => "WhatsApp",
    "outro"     => "Outro"
  }.freeze

  has_many :visits, class_name: "Ahoy::Visit", dependent: :nullify

  before_validation :fill_slug, on: :create
  before_validation { self.destination = normalized_destination }

  validates :name, presence: true, length: { maximum: 80 }
  validates :slug, presence: true, uniqueness: true, length: { maximum: 60 },
                   format: { with: /\A[a-z0-9][a-z0-9-]*\z/, message: "use só letras minúsculas, números e hífen" }
  validates :kind, inclusion: { in: KINDS.keys }
  validate :destination_inside_site

  scope :active, -> { where(active: true) }

  def self.available?
    table_exists?
  rescue StandardError
    false
  end

  def kind_label
    KINDS[kind] || kind
  end

  # Endereço que vai no QR Code e no material impresso
  def public_path
    "/l/#{slug}"
  end

  # Para onde a pessoa vai, com a marca que conta a visita para este link
  def redirect_path
    uri = URI.parse(destination)
    marks = { "utm_source" => "link", "utm_medium" => kind, "utm_campaign" => slug }
    query = URI.decode_www_form(uri.query.to_s).to_h.merge(marks)
    [ uri.path.presence || "/", "?", URI.encode_www_form(query), (uri.fragment ? "##{uri.fragment}" : "") ].join
  rescue URI::InvalidURIError
    "/?#{URI.encode_www_form(utm_source: "link", utm_medium: kind, utm_campaign: slug)}"
  end

  private

  def fill_slug
    return if slug.present?

    base = name.to_s.unicode_normalize(:nfkd).gsub(/[^\x00-\x7F]/, "").downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "").first(50).presence || "link"
    candidate = base
    n = 2
    while SiteLink.exists?(slug: candidate)
      candidate = "#{base}-#{n}"
      n += 1
    end
    self.slug = candidate
  end

  def normalized_destination
    value = destination.to_s.strip
    value = "/" if value.blank?
    value.start_with?("/") ? value : "/#{value}"
  end

  # Só páginas do próprio site: o link não pode virar porta para outro endereço
  def destination_inside_site
    if destination.to_s.start_with?("//") || destination.to_s.match?(%r{\A/[^?#]*://}) || destination.to_s.length > 200
      errors.add(:destination, "precisa ser uma página do site, como / ou /instalar")
    end
  end
end
