# Regras editáveis pela Central de administração, sem deploy (valor em jsonb).
#
#   AppConfig.mimo(:min_withdrawal_cents)  # regras dos Mimos e da carteira
#   AppConfig.app(:maintenance_mode)       # configurações do app
#   AppConfig.get("mimo_categories", [])   # leitura crua
#
# Sem linha gravada vale o padrão (os mesmos valores que eram fixos no código), então o
# app se comporta igual até alguém mudar algo no painel. Se a tabela ainda não existir
# (produção antes da migration), tudo cai no padrão.
class AppConfig < ApplicationRecord
  validates :key, presence: true, uniqueness: true

  MIMO_DEFAULTS = {
    "service_fee_bp"           => 1200,   # 12% sobre o valor do mimo (quem recebe fica com 88%)
    "gateway_fee_bp"           => 499,    # 4,99% do Mercado Pago, que sai de dentro dos 12%
    "custom_enabled"           => true,   # "Mimo do seu jeito"
    "custom_min_cents"         => 500,
    "custom_max_cents"         => 50_000,
    "phone_gift_enabled"       => false,  # mandar mimo para um telefone (convite por SMS) — ver MimoRules::PHONE_GIFT_READY
    "gift_claim_days"          => 30,
    "daily_send_limit_cents"   => 0,      # 0 = sem limite
    "min_withdrawal_cents"     => 30_000,
    "min_deposit_cents"        => 500,
    "kyc_required_to_withdraw" => false,
    "thanks_enabled"           => true
  }.freeze

  APP_DEFAULTS = {
    "map_radius_m"                  => 300,
    "free_likes_per_window"         => 47,  # curtidas a cada 5 h no Free
    "free_messages_per_day"         => 3,
    "max_photos"                    => 6,
    "stories_enabled"               => true,
    "stories_hours"                 => 24,
    "mimos_enabled"                 => true,
    "wallet_enabled"                => true,
    "city_search_enabled"           => true,
    "voice_messages_enabled"        => true,
    "maintenance_mode"              => false,
    "min_ios_version"               => "",
    "min_android_version"           => "",
    # Aviso leve de atualização (dá para fechar): versão mais nova nas lojas (AppState)
    "latest_ios_version"            => "",
    "latest_android_version"        => "",
    "kyc_ai_auto_approve_threshold" => 0.9,
    # Prazo máximo (dias) para apagar documento e selfie da verificação (KycDocuments).
    # É o número mostrado na autorização da tela de verificação.
    "kyc_documents_retention_days"  => 30,
    # Filtro de fotos (PhotoFilter, item 11 do painel). Desligado até o dono ligar na
    # tela Fotos da Central — e só funciona com as chaves da Amazon no ambiente.
    "photo_filter_enabled"          => false,
    "photo_filter_review_min"       => 50,  # nota de nudez a partir da qual vai para a fila
    "photo_filter_block_min"        => 90,  # a partir daqui é barrada
    "photo_filter_rescan_batch"     => 300, # fotos antigas conferidas por madrugada
    # Anúncios no Início (AdSlot, item 17 do painel): 1 a cada N pessoas passadas, até M
    # a cada 5 h, e quantos segundos até liberar o "Pular". Mudam na tela Anúncios.
    "ads_every_people"              => 13,
    "ads_max_per_window"            => 3,
    "ads_skip_seconds"              => 5
  }.freeze

  def self.available?
    @available = table_exists? if @available.nil? || !@available
    @available
  rescue ActiveRecord::ActiveRecordError
    false
  end

  def self.get(key, default = nil)
    return default unless available?

    row = find_by(key: key.to_s)
    row ? row.value : default
  rescue ActiveRecord::ActiveRecordError
    default
  end

  def self.set(key, value)
    find_or_initialize_by(key: key.to_s).tap do |row|
      row.value = value
      row.save!
    end
  end

  # ── Mimos e carteira ──────────────────────────────────────────────
  def self.mimo_settings
    MIMO_DEFAULTS.merge(get("mimo_settings", {}).to_h.slice(*MIMO_DEFAULTS.keys))
  end

  def self.mimo(key)
    mimo_settings.fetch(key.to_s)
  end

  def self.update_mimo_settings!(changes)
    set("mimo_settings", mimo_settings.merge(changes.to_h.stringify_keys.slice(*MIMO_DEFAULTS.keys)))
  end

  # ── App ───────────────────────────────────────────────────────────
  def self.app_settings
    APP_DEFAULTS.merge(get("app_settings", {}).to_h.slice(*APP_DEFAULTS.keys))
  end

  def self.app(key)
    app_settings.fetch(key.to_s)
  end

  # Raio do mapa: a Central só deixa escolher entre 50 e 300 m, porque o sistema nunca
  # mostra ninguém além de 300 m (User::MAP_RADIUS_KM) e a Política de Privacidade
  # promete esse limite. Um valor maior gravado antes da trava (a Central aceitava
  # até 5.000) também para em 300 aqui.
  MAP_RADIUS_MIN_M = 50
  MAP_RADIUS_MAX_M = (User::MAP_RADIUS_KM * 1000).round

  def self.map_radius_m
    app(:map_radius_m).to_i.clamp(MAP_RADIUS_MIN_M, MAP_RADIUS_MAX_M)
  end

  def self.update_app_settings!(changes)
    set("app_settings", app_settings.merge(changes.to_h.stringify_keys.slice(*APP_DEFAULTS.keys)))
  end
end
