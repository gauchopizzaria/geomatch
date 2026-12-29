class MimoItem < ApplicationRecord
  # Categorias do catálogo, na ordem da tela "Enviar um Mimo". title é o cabeçalho
  # da seção ("MIMOS RÁPIDOS"); chip é o botão curto do topo ("Rápidos").
  CATEGORIES = [
    { key: "rapidos",   title: "Mimos rápidos", chip: "Rápidos" },
    { key: "bebidas",   title: "Bebidas",       chip: "Bebidas" },
    { key: "comidas",   title: "Comidas",       chip: "Comidas" },
    { key: "beleza",    title: "Beleza",        chip: "Beleza" },
    { key: "presentes", title: "Presentes",     chip: "Presentes" },
    { key: "fitness",   title: "Fitness",       chip: "Fitness" },
    { key: "role",      title: "Rolê",          chip: "Rolê" },
    { key: "vip",       title: "VIP",           chip: "VIP" }
  ].freeze
  CATEGORY_KEYS = CATEGORIES.map { |category| category[:key] }.freeze
  DEFAULT_ICONS = {
    "rapidos" => "🌹", "bebidas" => "🍹", "comidas" => "🍔", "beleza" => "💅",
    "presentes" => "🎁", "fitness" => "🏋️", "role" => "🎉", "vip" => "👑"
  }.freeze

  # Os três níveis de todo mimo do catálogo. O Especial já vem marcado na tela.
  TIER_KEYS    = %w[simples especial premium].freeze
  TIER_NAMES   = { "simples" => "Simples", "especial" => "Especial", "premium" => "Premium" }.freeze
  DEFAULT_TIER = "especial".freeze

  monetize :price_cents
  monetize :receiver_value_cents, as: "receiver_value"

  has_many :mimo_transactions, dependent: :restrict_with_error
  # Foto do mimo (item 16 do painel do ADM 2), pelo Cloudinary. Sem foto, vale o emoji.
  has_one_attached :photo
  # Voucher de parceiro (item 16): em vez de saldo, quem recebe ganha um código para
  # retirar o produto na loja. Os mimos de antes continuam como saldo (reward_kind "balance").
  belongs_to :partner, optional: true

  REWARD_KINDS = { "balance" => "Saldo na carteira", "voucher" => "Voucher do parceiro" }.freeze
  EXPIRY_ACTIONS = { "balance" => "Vira saldo para quem recebeu", "refund" => "Volta para quem enviou" }.freeze
  VOUCHER_TIER = "voucher".freeze

  validates :name, presence: true, uniqueness: true
  validates :price_cents, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :receiver_value_cents, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :category, inclusion: { in: ->(_) { MimoItem.category_keys } }, allow_nil: true

  # Margem da plataforma (price_cents - receiver_value_cents) não pode ser negativa —
  # a plataforma nunca repassa mais do que cobrou do remetente.
  validate :receiver_value_cannot_exceed_price
  validate :tiers_must_be_complete
  validate :voucher_fields_complete

  scope :active,   -> { where(active: true) }
  scope :ordered,  -> { order(:position, :id) }
  # Removido na Central (some do catálogo e do painel; o histórico continua apontando)
  scope :unarchived, -> { column_names.include?("archived_at") ? where(archived_at: nil) : all }

  # Categorias do catálogo, na ordem da tela: as fixas (CATEGORIES) com o que foi mudado
  # na Central de administração (nome, ícone, ordem, ligada) + as criadas lá.
  # Guardadas em AppConfig "mimo_categories": [{ id, key, name, icon, position, active }].
  # id numérico (a Central usa números): as fixas são 1..8, na ordem de CATEGORIES.
  # → [{ id:, key:, title:, chip:, icon:, position:, active: }]
  def self.categories(include_inactive: false)
    saved = Array(AppConfig.get("mimo_categories", [])).map { |row| row.to_h.stringify_keys }.index_by { |row| row["key"] }

    fixed = CATEGORIES.each_with_index.map do |category, index|
      row = saved.delete(category[:key]) || {}
      { id: (row["id"] || index + 1).to_i, key: category[:key], title: row["name"].presence || category[:title],
        chip: row["name"].presence || category[:chip], icon: row["icon"].presence || DEFAULT_ICONS[category[:key]],
        position: (row["position"] || index + 1).to_i, active: row.fetch("active", true) != false }
    end
    added = saved.values.map do |row|
      { id: row["id"].to_i, key: row["key"], title: row["name"], chip: row["name"], icon: row["icon"].presence || "🎁",
        position: row["position"].to_i, active: row.fetch("active", true) != false }
    end

    list = (fixed + added).sort_by { |category| [ category[:position], category[:key] ] }
    include_inactive ? list : list.select { |category| category[:active] }
  end

  def self.category_keys
    categories(include_inactive: true).map { |category| category[:key] }
  end

  # Itens do catálogo novo (com categoria e níveis), agrupados na ordem da tela
  def self.catalog
    visible = categories
    items = active.unarchived.where(category: visible.map { |category| category[:key] })
                  .ordered.to_a.select { |item| item.voucher? ? item.voucher_on_sale? : item.tiered? }.group_by(&:category)
    visible.filter_map do |category|
      list = items[category[:key]]
      category.merge(items: list) if list.present?
    end
  end

  def tiered?
    tiers.is_a?(Array) && tiers.size == TIER_KEYS.size
  end

  def voucher?
    has_attribute?(:reward_kind) && reward_kind == "voucher"
  end

  # No catálogo só se os vouchers estiverem ligados, o parceiro ativo e houver estoque
  def voucher_on_sale?
    voucher? && VoucherRules.enabled? && partner&.active? && VoucherRules.stock_left(self) != 0
  end

  # Voucher tem um preço só: um "nível" único para a folha de envio
  def voucher_tier
    { key: VOUCHER_TIER, name: "Voucher", label: name, price_cents: price_cents.to_i }
  end

  def photo_url
    return nil unless photo.attached?

    Rails.application.routes.url_helpers.rails_blob_path(photo, only_path: true)
  rescue StandardError
    nil
  end

  # { key:, name: "Especial", label: "rosa vermelha", price_cents: 490 }
  def tier(key)
    data = Array(tiers).find { |entry| entry["key"] == key.to_s }
    return nil unless data

    { key: data["key"], name: TIER_NAMES[data["key"]], label: data["label"].to_s, price_cents: data["price_cents"].to_i }
  end

  def tier_list
    TIER_KEYS.filter_map { |key| tier(key) }
  end

  # "a partir de" do card: o nível mais barato (Simples)
  def starting_price_cents
    tier_list.map { |entry| entry[:price_cents] }.min || price_cents
  end

  def vip?
    category == "vip"
  end

  private

  def receiver_value_cannot_exceed_price
    return if receiver_value_cents.nil? || price_cents.nil?

    if receiver_value_cents > price_cents
      errors.add(:receiver_value_cents, "não pode ser maior que o preço cobrado do remetente")
    end
  end

  # Mimo sem níveis (o catálogo antigo) continua válido; com níveis, precisa dos três,
  # cada um com nome e preço positivo
  def voucher_fields_complete
    return unless voucher?

    errors.add(:base, "Voucher: escolha o parceiro.") if partner_id.blank?
    errors.add(:base, "Voucher: informe um preço maior que zero.") unless price_cents.to_i.positive?
    if partner_payout_cents.nil? || partner_payout_cents.negative? || partner_payout_cents > price_cents.to_i
      errors.add(:base, "Voucher: quanto o parceiro recebe precisa ficar entre zero e o preço.")
    end
    errors.add(:base, "Voucher: validade de 1 a 365 dias.") unless voucher_valid_days.to_i.between?(1, 365)
    errors.add(:base, "Voucher: escreva como retirar.") if redeem_instructions.to_s.strip.empty?
    errors.add(:base, "Voucher: escolha o que acontece se vencer.") unless EXPIRY_ACTIONS.key?(expiry_action)
    errors.add(:base, "Voucher: quantidade máxima precisa ser positiva.") if max_quantity.present? && max_quantity <= 0
  end

  # Voucher tem um preço só (item 16), sem os três níveis
  def tiers_must_be_complete
    return if tiers.blank? || voucher?

    keys = Array(tiers).map { |entry| entry.is_a?(Hash) ? entry["key"] : nil }
    unless keys.sort == TIER_KEYS.sort
      errors.add(:tiers, "precisa ter os níveis #{TIER_KEYS.join(', ')}")
      return
    end

    Array(tiers).each do |entry|
      if entry["label"].to_s.strip.empty? || entry["price_cents"].to_i <= 0
        errors.add(:tiers, "#{entry['key']}: informe o nome e um preço maior que zero")
      end
    end
  end
end
