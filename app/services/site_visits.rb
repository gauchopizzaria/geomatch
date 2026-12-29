# Visitas do site (etapa 4 do documento "GeoMatch painel do ADM 2"), contadas com o Ahoy.
#
# Regras do documento:
#   - sem cookies de rastreio: o Ahoy reconhece a visita pelo IP mascarado + navegador
#     (Ahoy.cookies = :none). Por isso o número de visitantes é aproximado;
#   - não guarda o IP nem passa nada a terceiros: a cidade sai de uma base local (Geo);
#   - não conta robôs, o vigia de queda (/up e monitores) nem a equipe;
#   - a contagem nunca pode deixar o site lento nem impedir que ele abra: tudo aqui
#     engole o erro e segue;
#   - nasce DESLIGADA: só o dono liga, na tela Visitas, depois de atualizar a Política.
#
# Onde conta: páginas do site (TracksSiteVisits) e os eventos que o navegador manda para
# POST /site/evento (SiteEventsController, site_stats_controller.js).
module SiteVisits
  # Eventos aceitos e o que cada um pode levar
  EVENTS = %w[$view section scroll time click video share].freeze
  CLICK_TARGETS = {
    "ios"     => "Baixar para iPhone",
    "android" => "Baixar para Android",
    "signup"  => "Criar conta",
    "plus"    => "Plus",
    "gold"    => "Gold"
  }.freeze
  SHARE_CHANNELS = { "whatsapp" => "WhatsApp", "copy" => "Copiar link", "native" => "Menu do celular" }.freeze
  VIDEO_ACTIONS = %w[play complete].freeze
  SCROLL_DEPTHS = [ 25, 50, 75, 100 ].freeze

  SOURCES = {
    "instagram" => "Instagram",
    "google"    => "Google",
    "whatsapp"  => "WhatsApp",
    "facebook"  => "Facebook",
    "tiktok"    => "TikTok",
    "ad"        => "Anúncio",
    "link"      => "Links de divulgação",
    "share"     => "Compartilhamento",
    "direct"    => "Link direto",
    "other"     => "Outros sites"
  }.freeze

  ONLINE_WINDOW = 5.minutes
  MONITOR_UA = /uptime|pingdom|statuscake|better ?stack|betteruptime|site24x7|newrelic|datadog|render\/|kube-probe|health.?check|monitor/i
  AD_CLICK_IDS = %w[gclid gbraid wbraid ttclid msclkid dclid].freeze
  PAID_MEDIUMS = %w[cpc ppc paid paid_social paidsocial ads ad display banner].freeze
  STAFF_COOKIE = "gm_staff".freeze

  module_function

  # Tabelas criadas (migration 20261229180000)
  def available?
    Ahoy::Visit.table_exists? && Ahoy::Event.table_exists?
  rescue StandardError
    false
  end

  def enabled?
    AppConfig.available? && AppConfig.get("visits_enabled", false) == true && available?
  rescue StandardError
    false
  end

  # Ahoy.exclude_method: true = não conta. Vale para visitas, eventos e para ligar a
  # visita à conta no login (gancho do Warden, sem controller).
  def exclude?(controller, request)
    return true if request.nil?

    env = request.env
    return env["geomatch.site_visits.exclude"] if env.key?("geomatch.site_visits.exclude")

    env["geomatch.site_visits.exclude"] = !enabled? || staff?(controller, request) || monitor?(request)
  rescue StandardError
    true
  end

  def staff?(controller, request)
    return true if request.cookies[STAFF_COOKIE].present?

    user = controller.respond_to?(:current_user, true) ? controller.send(:current_user) : request.env["warden"]&.user(:user)
    user.respond_to?(:admin?) && user.admin?
  rescue StandardError
    false
  end

  def monitor?(request)
    request.path == "/up" || request.user_agent.to_s.match?(MONITOR_UA)
  end

  # Página do site vista (chamado antes de renderizar, só em GET HTML)
  def track_page!(controller)
    request = controller.request
    return false unless request.get? && request.format.html?
    return false if exclude?(controller, request)

    controller.ahoy.track("$view", { "page" => request.path })
    true
  rescue StandardError => e
    Rails.logger.warn("[SiteVisits] página não contada: #{e.class}: #{e.message}")
    false
  end

  # Evento mandado pelo navegador. Devolve false para o que não está na lista.
  def record!(controller, name, raw)
    props = clean(name.to_s, raw.to_h.stringify_keys)
    return false unless props
    return false if exclude?(controller, controller.request)

    controller.ahoy.track(name.to_s, props)
    true
  rescue StandardError => e
    Rails.logger.warn("[SiteVisits] evento não contado: #{e.class}: #{e.message}")
    false
  end

  def clean(name, raw)
    page = raw["page"].to_s
    page = "/" unless page.start_with?("/") && page.length <= 200
    page = page.split(/[?#]/).first.presence || "/"

    case name
    when "section"
      section = raw["section"].to_s.strip.first(60)
      section.present? ? { "page" => page, "section" => section } : nil
    when "scroll"
      depth = raw["depth"].to_i
      SCROLL_DEPTHS.include?(depth) ? { "page" => page, "depth" => depth } : nil
    when "time"
      seconds = raw["seconds"].to_i
      seconds.between?(1, 3600) ? { "page" => page, "seconds" => seconds } : nil
    when "click"
      CLICK_TARGETS.key?(raw["target"].to_s) ? { "page" => page, "target" => raw["target"].to_s } : nil
    when "video"
      action = raw["action"].to_s
      VIDEO_ACTIONS.include?(action) ? { "page" => page, "action" => action, "video" => raw["video"].to_s.first(80).presence }.compact : nil
    when "share"
      SHARE_CHANNELS.key?(raw["channel"].to_s) ? { "page" => page, "channel" => raw["channel"].to_s } : nil
    end
  end

  # Campos extras gravados quando a visita nasce (Ahoy::Store#track_visit)
  def visit_extras(data, request)
    landing = parse_query(data[:landing_page])
    link = SiteLink.available? && data[:utm_source].to_s == "link" ? SiteLink.find_by(slug: data[:utm_campaign].to_s) : nil
    extras = { source: classify(data, landing, request&.user_agent, link), site_link_id: link&.id }
    extras.merge(Geo.lookup(request&.remote_ip))
  rescue StandardError => e
    Rails.logger.warn("[SiteVisits] origem/cidade não gravadas: #{e.class}: #{e.message}")
    {}
  end

  def classify(data, landing, user_agent, link)
    utm = data[:utm_source].to_s.downcase
    medium = data[:utm_medium].to_s.downcase
    ref = data[:referring_domain].to_s.downcase
    ua = user_agent.to_s

    return "link" if link
    return "share" if utm == "share"
    return "ad" if AD_CLICK_IDS.any? { |k| landing.key?(k) } || PAID_MEDIUMS.include?(medium)
    return "instagram" if utm.include?("instagram") || utm == "ig" || ref.include?("instagram") || ua.include?("Instagram")
    return "facebook" if utm.match?(/facebook|\Afb\z/) || ref.match?(/facebook\.|(\A|\.)fb\.(com|me)/) || ua.match?(/FBAN|FBAV/)
    return "whatsapp" if utm.include?("whatsapp") || ref.match?(/whatsapp|(\A|\.)wa\.me/) || ua.include?("WhatsApp")
    return "tiktok" if utm.include?("tiktok") || ref.include?("tiktok") || ua.match?(/musical_ly|TikTok|BytedanceWebview/)
    return "google" if utm.include?("google") || ref.match?(/(\A|\.)google\./)
    return "direct" if ref.blank? || own_host?(ref)

    "other"
  end

  def own_host?(host)
    host = host.to_s.sub(/\Awww\./, "")
    hosts = [ "geomatchbr.com.br", "geomatchbr.com", ENV["APP_BASE_URL"].to_s.sub(%r{\Ahttps?://}, "").split("/").first.to_s.sub(/\Awww\./, "") ]
    hosts.reject(&:blank?).include?(host) || host == "localhost" || host.start_with?("127.")
  end

  def parse_query(url)
    query = URI.parse(url.to_s).query.to_s
    URI.decode_www_form(query).to_h
  rescue StandardError
    {}
  end

  # Cidade aproximada por uma base local de IPs (GeoLite2 City, grátis, da MaxMind).
  # O arquivo .mmdb fica no servidor (GEOIP_DB_PATH ou db/geoip/GeoLite2-City.mmdb); o
  # IP é consultado ali e descartado. Sem o arquivo, a cidade fica vazia.
  module Geo
    MUTEX = Mutex.new
    DEFAULT_PATH = "db/geoip/GeoLite2-City.mmdb".freeze

    module_function

    def path
      ENV["GEOIP_DB_PATH"].presence || Rails.root.join(DEFAULT_PATH).to_s
    end

    def ready?
      File.exist?(path)
    end

    def lookup(ip)
      return {} if ip.blank? || !ready?

      record = MUTEX.synchronize { reader.get(ip) }
      return {} unless record

      {
        city: record.dig("city", "names", "pt-BR") || record.dig("city", "names", "en"),
        region: record.dig("subdivisions", 0, "iso_code"),
        country: record.dig("country", "iso_code")
      }.compact
    rescue StandardError => e
      Rails.logger.warn("[SiteVisits::Geo] #{e.class}: #{e.message}")
      {}
    end

    def reader
      if @reader.nil? || @reader_path != path
        @reader = MaxMind::DB.new(path, mode: MaxMind::DB::MODE_FILE)
        @reader_path = path
      end
      @reader
    end
  end
end
