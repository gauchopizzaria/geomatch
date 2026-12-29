# Conteúdo editável da página inicial (Central › Editar site, etapa 5 do painel ADM 2).
#
# Padrões: config/site_content.json (os textos da página como ela era). Cada versão guarda só o
# que mudou (SiteVersion#content); na hora de desenhar, o publicado entra por cima dos padrões.
#
# Marcação dos textos (o resto sai escapado — nunca HTML de quem edita):
#   *palavra*    → faixa dourada (.hl / .hl-ink, conforme a seção)
#   **palavra**  → negrito
#   quebra de linha → <br>
#   {taxa_geomatch} e afins → número vindo das regras do sistema (PLACEHOLDERS)
#
# Ficam travados (não estão no JSON): título principal com a faixa dourada, botões de baixar,
# fotos e pins do mapa do topo, cartões de planos (preços vêm de Planos), Central de Segurança.
#
# Se o conteúdo publicado der erro, a seção volta aos padrões (SiteContentHelper#site_section);
# sem as tabelas ou sem nada publicado, a página é a de sempre.
class SiteContent
  DEFAULTS_FILE = Rails.root.join("config/site_content.json")

  SECTIONS = {
    "como_funciona" => "Como funciona",
    "onde_usar"     => "Onde usar",
    "conheca_app"   => "Conheça o app",
    "seguranca"     => "Segurança",
    "filtro"        => "Explorar cidades",
    "gold"          => "GeoMatch Gold",
    "mimos"         => "Mimos",
    "depoimentos"   => "Depoimentos",
    "historia"      => "Nossa história",
    "perguntas"     => "Perguntas",
    "empresas"      => "Empresas e imprensa"
  }.freeze
  FIXED_SECTIONS = { "hero" => "Topo (hero)", "baixar" => "Chamada final (baixar)" }.freeze

  # Listas livres (criar, apagar, reordenar). O resto dos arrays tem tamanho fixo.
  STRING_LISTS = { "hero.proof" => 40, "hero.marquee" => 30, "onde_usar.marquee" => 30, "empresas.kinds" => 30 }.freeze
  ITEM_LISTS = {
    "depoimentos.items" => { max: 24, required: %w[quote name],
                             fields: { "badge" => 40, "quote" => 420, "name" => 40, "place" => 40, "wide" => :bool, "visible" => :bool } },
    "perguntas.items"   => { max: 30, required: %w[question answer],
                             fields: { "question" => 140, "answer" => 700, "open" => :bool, "visible" => :bool } }
  }.freeze
  LIST_MAX = 12

  LIMITS = {
    "kicker" => 40, "badge" => 40, "tag" => 40, "icon" => 8, "button" => 30, "title" => 90, "card_title" => 90,
    "sub" => 200, "support" => 220, "lead" => 200, "lead2" => 200, "text" => 360, "text2" => 360, "how" => 360,
    "closing" => 160, "fine" => 260, "inclusion" => 420, "card_text" => 140, "quote" => 200, "paragraphs" => 1000
  }.freeze
  ALT_LIMIT = 160

  PLACEHOLDERS = {
    "pessoa_fica"      => "quanto de cada Mimo fica com quem recebe (ex.: 88)",
    "taxa_geomatch"    => "taxa do GeoMatch nos Mimos (ex.: 12%)",
    "saque_minimo"     => "saque mínimo (ex.: R$ 20)",
    "dias_para_sacar"  => "dias até poder sacar um Mimo",
    "mensagens_gratis" => "mensagens grátis por dia (ex.: 3 mensagens)"
  }.freeze

  # Foto de cada campo de imagem quando nada foi enviado (as fotos de sempre do site)
  DEFAULT_IMAGES = {
    "conheca_app.rows.0.image" => "geomatch/site-mapa-oi.jpg",
    "conheca_app.rows.1.image" => "geomatch/site-inicio-oi.jpg",
    "conheca_app.rows.2.image" => "geomatch/site-conexao.jpg",
    "conheca_app.rows.3.image" => "geomatch/site-chat.jpg",
    "conheca_app.rows.4.image" => "geomatch/site-bloqueio.jpg",
    "conheca_app.rows.5.image" => "geomatch/site-cidades-oi.jpg",
    "conheca_app.rows.6.image" => "geomatch/site-perfil-oi.jpg",
    "conheca_app.rows.7.image" => "geomatch/site-seguranca.jpg",
    "mimos.image" => "geomatch/site-mimos.jpg",
    "mimos.image2" => "geomatch/site-mimo-ganhou.jpg"
  }.freeze

  BANNER_DEFAULT = { "enabled" => false, "text" => "", "link_label" => "", "link_url" => "", "ends_at" => nil }.freeze
  VIDEO_DEFAULT = { "asset_id" => nil, "after" => "conheca_app", "kicker" => "", "title" => "", "text" => "" }.freeze

  class << self
    def defaults
      @defaults = nil if Rails.env.development?
      @defaults ||= deep_freeze(JSON.parse(File.read(DEFAULTS_FILE)))
    end

    # Página publicada (ou os padrões). Nunca levanta erro.
    def page
      return defaults_page unless SiteVersion.available?

      version = SiteVersion.current
      version ? Page.new(version.content, version: version) : defaults_page
    rescue StandardError => e
      Rails.logger.error("[SiteContent] publicado ilegível: #{e.class}: #{e.message}")
      defaults_page
    end

    def defaults_page
      Page.new({})
    end

    # Prévia do rascunho (ou de qualquer versão) pelo link assinado que a Central gera
    def preview_page(token)
      id = verifier.verified(token.to_s, purpose: :site_preview)
      return nil unless id && SiteVersion.available?

      version = SiteVersion.find_by(id: id)
      version && Page.new(version.content, version: version, preview: true)
    rescue StandardError => e
      Rails.logger.warn("[SiteContent] prévia: #{e.class}: #{e.message}")
      nil
    end

    def preview_token(version, expires_in: 2.hours)
      verifier.generate(version.id, purpose: :site_preview, expires_in: expires_in)
    end

    # ── Limpeza do que chega da Central ──────────────────────────────────────
    # Só chaves conhecidas, textos cortados no limite, listas no máximo, fotos e vídeo só
    # de SiteAsset existente. Devolve só o que difere dos padrões.
    def sanitize(input)
      input = input.to_unsafe_h if input.respond_to?(:to_unsafe_h)
      input = input.is_a?(Hash) ? input.deep_stringify_keys : {}
      out = {}
      defaults.each do |key, dval|
        next unless input.key?(key)

        value = case key
        when "sections" then clean_sections(input[key])
        when "banner" then clean_banner(input[key])
        when "video" then clean_video(input[key])
        else clean_node(input[key], dval, key)
        end
        out[key] = value unless value.nil?
      end
      strip_defaults(out) || {}
    end

    # Conteúdo completo (padrões + mudanças)
    def merged(content)
      merge_node(defaults, content.is_a?(Hash) ? content : {}, "")
    end

    # Limite de cada campo de texto, pelo caminho ("hero.sub" → 200; listas: "perguntas.items.answer")
    def limits
      @limits ||= begin
        out = {}
        walk(defaults, "") do |path, value|
          out[path] = limit_for(path, value) if value.is_a?(String)
        end
        STRING_LISTS.each { |path, max| out[path] = max }
        ITEM_LISTS.each { |path, rule| rule[:fields].each { |f, lim| out["#{path}.#{f}"] = lim if lim.is_a?(Integer) } }
        out["banner.text"] = 140
        out["banner.link_label"] = 30
        out["banner.link_url"] = 300
        out["video.kicker"] = 40
        out["video.title"] = 90
        out["video.text"] = 300
        out
      end
    end

    # Caminhos que mudaram entre dois conteúdos (para o histórico)
    def changed_paths(before, after)
      a = flatten(merged(before))
      b = flatten(merged(after))
      (a.keys | b.keys).reject { |k| a[k] == b[k] }.sort
    end

    # Desenha cada seção com o conteúdo; devolve o erro da primeira que falhar (antes de publicar)
    def render_error(content)
      page = Page.new(content)
      (FIXED_SECTIONS.keys + SECTIONS.keys + %w[banner video]).each do |key|
        ApplicationController.renderer.render(partial: "pages/landing/#{key}", locals: { s: page })
      end
      nil
    rescue StandardError => e
      "#{e.class}: #{e.message}".first(300)
    end

    def placeholder_value(name)
      h = ApplicationController.helpers
      case name
      when "pessoa_fica" then (100 - MimoFeeCalculator.service_fee_rate * 100).round.to_s
      when "taxa_geomatch" then h.mimo_fee_percent
      when "saque_minimo" then h.mimo_withdraw_minimum
      when "dias_para_sacar" then h.mimo_hold_days.to_s
      when "mensagens_gratis" then h.pluralize(AppConfig.app(:free_messages_per_day).to_i, "mensagem", plural: "mensagens")
      end
    rescue StandardError => e
      Rails.logger.warn("[SiteContent] {#{name}}: #{e.class}: #{e.message}")
      nil
    end

    def dig(data, path)
      path.to_s.split(".").reduce(data) do |node, key|
        case node
        when Hash then node[key]
        when Array then key.match?(/\A\d+\z/) ? node[key.to_i] : nil
        end
      end
    end

    private

    def verifier
      Rails.application.message_verifier(:site_preview)
    end

    def deep_freeze(obj)
      case obj
      when Hash then obj.each_value { |v| deep_freeze(v) }
      when Array then obj.each { |v| deep_freeze(v) }
      end
      obj.freeze
    end

    def join(path, key)
      path.empty? ? key.to_s : "#{path}.#{key}"
    end

    def walk(node, path, &block)
      case node
      when Hash then node.each { |k, v| walk(v, join(path, k), &block) }
      when Array
        return if STRING_LISTS.key?(path) || ITEM_LISTS.key?(path) || path == "sections"

        node.each_with_index { |v, i| walk(v, join(path, i), &block) }
      else yield path, node
      end
    end

    def flatten(data, path = "", out = {})
      case data
      when Hash then data.each { |k, v| flatten(v, join(path, k), out) }
      when Array
        if STRING_LISTS.key?(path) || ITEM_LISTS.key?(path) || path == "sections"
          out[path] = data
        else
          data.each_with_index { |v, i| flatten(v, join(path, i), out) }
        end
      else out[path] = data
      end
      out
    end

    def limit_for(path, default)
      key = path.split(".").last
      key = path.split(".")[-2] if key.match?(/\A\d+\z/)
      base = key.end_with?("_alt") ? ALT_LIMIT : LIMITS.fetch(key, 300)
      [ base, (default.to_s.length * 1.25).ceil ].max
    end

    def image_key?(key)
      key.to_s.match?(/\Aimage\d*\z/)
    end

    def clean_text(value, limit)
      return nil unless value.is_a?(String) || value.is_a?(Numeric)

      text = value.to_s.unicode_normalize(:nfc).gsub(/\r\n?/, "\n").gsub(/[\u0000-\u0009\u000B-\u001F\u007F]/, "")
      text.gsub(/\n{3,}/, "\n\n").strip.first(limit)
    end

    def clean_node(value, dval, path)
      case dval
      when Hash
        return nil unless value.is_a?(Hash)

        dval.each_with_object({}) do |(k, dv), h|
          next unless value.key?(k)

          h[k] = image_key?(k) && dv.nil? ? clean_asset(value[k], "image") : clean_node(value[k], dv, join(path, k))
        end
      when Array
        return clean_string_list(value, STRING_LISTS[path]) if STRING_LISTS.key?(path)
        return clean_item_list(value, ITEM_LISTS[path]) if ITEM_LISTS.key?(path)
        return nil unless value.is_a?(Array)

        dval.each_with_index.map { |dv, i| clean_node(value[i], dv, join(path, i)) }
      when String then clean_text(value, limit_for(path, dval))
      end
    end

    def clean_asset(value, kind)
      id = value.to_s[/\A\d+\z/]&.to_i
      id && SiteAsset.available? && SiteAsset.where(kind: kind).exists?(id) ? id : nil
    end

    def clean_string_list(value, limit)
      return nil unless value.is_a?(Array)

      list = value.filter_map { |v| clean_text(v, limit).presence }.first(LIST_MAX)
      list.presence
    end

    def clean_item_list(value, rule)
      return nil unless value.is_a?(Array)

      seen = {}
      value.filter_map do |raw|
        next unless raw.is_a?(Hash)

        raw = raw.stringify_keys
        item = rule[:fields].to_h do |field, lim|
          [ field, lim == :bool ? ActiveModel::Type::Boolean.new.cast(raw[field]) != false : clean_text(raw[field], lim).to_s ]
        end
        item["open"] = ActiveModel::Type::Boolean.new.cast(raw["open"]) == true if item.key?("open")
        item["wide"] = ActiveModel::Type::Boolean.new.cast(raw["wide"]) == true if item.key?("wide")
        next if rule[:required].any? { |f| item[f].blank? }

        id = raw["id"].to_s[/\A[\w-]{1,24}\z/]
        id = SecureRandom.hex(4) if id.nil? || seen[id]
        seen[id] = true
        { "id" => id }.merge(item)
      end.first(rule[:max])
    end

    def clean_sections(value)
      return nil unless value.is_a?(Array)

      seen = {}
      list = value.filter_map do |raw|
        raw = raw.stringify_keys if raw.is_a?(Hash)
        key = raw.is_a?(Hash) ? raw["key"].to_s : raw.to_s
        next if !SECTIONS.key?(key) || seen[key]

        seen[key] = true
        { "key" => key, "visible" => raw.is_a?(Hash) ? ActiveModel::Type::Boolean.new.cast(raw["visible"]) != false : true }
      end
      list + (SECTIONS.keys - seen.keys).map { |key| { "key" => key, "visible" => true } }
    end

    def clean_banner(value)
      return nil unless value.is_a?(Hash)

      value = value.stringify_keys
      ends = begin
        Date.iso8601(value["ends_at"].to_s).iso8601 if value["ends_at"].present?
      rescue ArgumentError
        nil
      end
      { "enabled" => ActiveModel::Type::Boolean.new.cast(value["enabled"]) == true,
        "text" => clean_text(value["text"], 140).to_s,
        "link_label" => clean_text(value["link_label"], 30).to_s,
        "link_url" => clean_url(value["link_url"]),
        "ends_at" => ends }
    end

    def clean_video(value)
      return nil unless value.is_a?(Hash)

      value = value.stringify_keys
      after = value["after"].to_s
      { "asset_id" => clean_asset(value["asset_id"], "video"),
        "after" => SECTIONS.key?(after) ? after : VIDEO_DEFAULT["after"],
        "kicker" => clean_text(value["kicker"], 40).to_s,
        "title" => clean_text(value["title"], 90).to_s,
        "text" => clean_text(value["text"], 300).to_s }
    end

    # Só endereço do próprio site ("/plans", "#baixar") ou https://
    def clean_url(value)
      url = value.to_s.strip.first(300)
      return "" if url.blank?
      return url if url.match?(%r{\A(/(?!/)|#)[^\s<>"]*\z})
      return url if url.match?(%r{\Ahttps://[^\s<>"]+\z}i)

      ""
    end

    def strip_defaults(content, dval = defaults, path = "")
      case content
      when Hash
        content.each_with_object({}) do |(k, v), h|
          dv = dval.is_a?(Hash) ? dval[k] : nil
          stripped = strip_defaults(v, dv, join(path, k))
          h[k] = stripped unless stripped.nil?
        end.presence
      when Array
        return (content == dval ? nil : content) if STRING_LISTS.key?(path) || ITEM_LISTS.key?(path) || path == "sections"

        list = content.each_with_index.map { |v, i| strip_defaults(v, dval.is_a?(Array) ? dval[i] : nil, join(path, i)) }
        list.compact.empty? ? nil : list
      else
        content == dval || (content.is_a?(String) && content.blank? && dval.is_a?(String)) ? nil : content
      end
    end

    def merge_node(dval, cval, path)
      case dval
      when Hash
        return dval unless cval.is_a?(Hash)

        dval.to_h { |k, dv| [ k, cval.key?(k) ? merge_node(dv, cval[k], join(path, k)) : dv ] }
      when Array
        return dval unless cval.is_a?(Array)
        return cval.presence || dval if STRING_LISTS.key?(path) || ITEM_LISTS.key?(path) || path == "sections"

        dval.each_with_index.map { |dv, i| merge_node(dv, cval[i], join(path, i)) }
      else
        cval.nil? || (cval.is_a?(String) && cval.blank? && dval.is_a?(String) && dval.present?) ? dval : cval
      end
    end
  end

  # O que as seções (app/views/pages/landing/_*.html.erb) recebem como `s`
  class Page
    attr_reader :data, :version

    def initialize(content, version: nil, preview: false)
      @content = content.is_a?(Hash) ? content : {}
      @version = version
      @preview = preview
      @data = SiteContent.merged(@content)
      @placeholders = {}
    end

    def preview?
      @preview
    end

    def defaults?
      @content.empty?
    end

    # Para onde a seção volta se este conteúdo der erro: o publicado (na prévia) ou os padrões
    def fallback
      preview? ? SiteContent.page : SiteContent.defaults_page
    end

    def t(path, hl: "hl")
      value = SiteContent.dig(@data, path)
      value = default(path) unless value.is_a?(String) && value.present?
      format(value, hl: hl)
    rescue StandardError => e
      Rails.logger.error("[SiteContent] #{path}: #{e.class}: #{e.message}")
      ERB::Util.html_escape(default(path).to_s)
    end

    def format(text, hl: "hl")
      html = ERB::Util.html_escape(text.to_s).to_str
      html = html.gsub(/\*\*(.+?)\*\*/m) { "<strong>#{Regexp.last_match(1)}</strong>" }
      html = html.gsub(/\*(.+?)\*/m) { %(<span class="#{hl}">#{Regexp.last_match(1)}</span>) }
      html = html.gsub(/\{(\w+)\}/) { placeholder(Regexp.last_match(1)) || Regexp.last_match(0) }
      html.gsub(/\n/, "<br>").html_safe # rubocop:disable Rails/OutputSafety -- texto escapado acima
    end

    def list(path)
      value = SiteContent.dig(@data, path)
      value = default(path) unless value.is_a?(Array) && value.any?
      Array(value).map(&:to_s)
    end

    def visible_items(path)
      Array(SiteContent.dig(@data, path)).select { |item| item.is_a?(Hash) && item["visible"] != false }
    end

    # Foto de tela de celular: a enviada na Central ou a do site (DEFAULT_IMAGES)
    def image(path)
      alt = SiteContent.dig(@data, "#{path}_alt").presence || default("#{path}_alt")
      src = asset(SiteContent.dig(@data, path), "image")&.url || helpers.asset_path(SiteContent::DEFAULT_IMAGES.fetch(path))
      helpers.tag.img(src: src, alt: alt, loading: "lazy")
    end

    def sections
      visible = Array(@data["sections"]).select { |s| s["visible"] != false }.map { |s| s["key"] }
      visible & SiteContent::SECTIONS.keys
    end

    # Vídeo depois da seção escolhida; se ela estiver escondida, depois da última visível antes dela
    def video_after?(key)
      video_asset.present? && video_slot == key
    end

    def video
      v = @data["video"] || {}
      asset = video_asset
      return nil unless asset

      { url: asset.url, poster: asset.poster_url, kicker: v["kicker"].to_s, title: v["title"].to_s, text: v["text"].to_s }
    end

    # Faixa no topo: ligada, com texto e dentro da data (até o fim do dia, horário de Brasília)
    def banner
      b = @data["banner"] || {}
      return nil unless b["enabled"] && b["text"].present?

      ends = (Date.iso8601(b["ends_at"].to_s) rescue nil) if b["ends_at"].present?
      return nil if ends && Time.current.in_time_zone("America/Sao_Paulo").to_date > ends

      { text: b["text"], link_label: b["link_label"].presence, link_url: b["link_url"].presence }
    end

    private

    def helpers
      ActionController::Base.helpers
    end

    def default(path)
      SiteContent.dig(SiteContent.defaults, path)
    end

    def placeholder(name)
      return nil unless SiteContent::PLACEHOLDERS.key?(name)

      @placeholders[name] ||= ERB::Util.html_escape(SiteContent.placeholder_value(name).to_s)
    end

    def asset(id, kind)
      return nil if id.blank? || !SiteAsset.available?

      @assets ||= {}
      @assets[[ id, kind ]] ||= SiteAsset.with_attached_file.with_attached_poster.find_by(id: id, kind: kind) || false
      @assets[[ id, kind ]] || nil
    end

    def video_asset
      asset(@data.dig("video", "asset_id"), "video")
    end

    def video_slot
      after = @data.dig("video", "after").to_s
      visible = sections
      return after if visible.include?(after)

      order = Array(@data["sections"]).map { |s| s["key"] }
      idx = order.index(after) || 0
      order.first(idx).reverse.find { |k| visible.include?(k) } || visible.first
    end
  end
end
