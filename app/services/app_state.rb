# Aparelho, versão do app e permissão de localização do celular (itens 2 e 6 do painel).
#
#   AppState.record!(user, platform: "android", version: "2.4.1", permission: "always")
#   AppState.notice(platform: "android", version: "2.3.0")
#     # => { level: "required", store_url: "...", message: "..." } ou nil
#
# A versão mínima ("min_*_version", Central › Configurações) é o aviso OBRIGATÓRIO, só
# para defeito grave ou segurança. A "latest_*_version" é o aviso leve, que dá para
# fechar, para novidades. Campo vazio = sem aviso.
#
# Sem as colunas (SQL da migration 20261229140000 não rodado) record! não grava nada.
module AppState
  PLATFORMS   = %w[ios android web].freeze
  PERMISSIONS = %w[always when_in_use denied prompt unknown].freeze
  PLATFORM_LABELS   = { "ios" => "iPhone", "android" => "Android", "web" => "Navegador" }.freeze
  PERMISSION_LABELS = {
    "always" => "Sempre", "when_in_use" => "Durante o uso", "denied" => "Não permitir",
    "prompt" => "Ainda não respondeu", "unknown" => "O app não informou"
  }.freeze
  CHOICE_LABELS = {
    "undecided" => "Ainda não respondeu", "off" => "Não compartilha",
    "foreground" => "Só com o app aberto", "background" => "Também em segundo plano"
  }.freeze
  STORE_URLS = {
    "android" => "https://play.google.com/store/apps/details?id=com.geomatch.app",
    "ios"     => "/instalar" # o app do iPhone sai pelo TestFlight (pages#testflight_guide)
  }.freeze

  module_function

  def available?
    User.column_names.include?("app_state_at")
  rescue StandardError
    false
  end

  def record!(user, platform:, version:, permission:)
    return false unless user && available?

    attrs = {
      app_platform: PLATFORMS.include?(platform.to_s) ? platform.to_s : nil,
      app_version: clean_version(version),
      device_location_permission: PERMISSIONS.include?(permission.to_s) ? permission.to_s : "unknown",
      app_state_at: Time.current
    }
    # Navegador não sobrescreve o que o app nativo contou (a pessoa usa os dois)
    return false if attrs[:app_platform] == "web" && user.app_platform.in?(%w[ios android]) && user.app_state_at.to_i > 7.days.ago.to_i

    user.update_columns(attrs)
    true
  end

  def clean_version(value)
    v = value.to_s[/\d+(?:\.\d+){0,3}/]
    v.presence
  end

  # -1, 0, 1 como <=>. "2.10" > "2.9".
  def compare(a, b)
    Gem::Version.new(a) <=> Gem::Version.new(b)
  rescue ArgumentError
    0
  end

  def notice(platform:, version:)
    return nil unless %w[ios android].include?(platform.to_s)

    min    = AppConfig.app(:"min_#{platform}_version").to_s.strip
    latest = AppConfig.app(:"latest_#{platform}_version").to_s.strip
    version = clean_version(version)
    store = STORE_URLS[platform.to_s]

    if min.present? && (version.nil? ? false : compare(version, min).negative?)
      { level: "required", store_url: store, min_version: min,
        message: "Esta versão do GeoMatch precisa ser atualizada para continuar funcionando direito. Leva menos de um minuto." }
    elsif (latest.present? && version && compare(version, latest).negative?) || (version.nil? && (min.present? || latest.present?))
      # Versão desconhecida (app antigo que ainda não conta a versão): só o aviso leve
      { level: "soft", store_url: store, latest_version: latest.presence || min,
        message: "Tem uma versão nova do GeoMatch, com correções no mapa. Atualize quando puder." }
    end
  end
end
