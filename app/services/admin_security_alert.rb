# Avisos de segurança para o dono da Central (Samuel) — item 8 do documento do painel:
#   :new_device    — alguém entrou na Central por um aparelho novo
#   :login_locked  — a entrada de um administrador travou por senha/código errado
#   :price_changed — um preço mudou (plano, valor avulso, mimo, taxa)
#   :site_published — (Editar site, etapa 5)
# Vai por e-mail e notificação no celular (BulkPushSender). Falha de envio nunca
# quebra a ação que gerou o aviso.
class AdminSecurityAlert
  TITLES = {
    new_device:     "Entrada na Central por um aparelho novo",
    login_locked:   "Entrada da Central travada",
    price_changed:  "Um preço mudou no GeoMatch",
    site_published: "O site foi publicado"
  }.freeze

  def self.notify(kind, about:, details: {})
    new(kind, about, details).deliver
  end

  # 189.20.33.120 → 189.20.33.x (não guardamos o IP completo)
  def self.mask_ip(ip)
    return nil if ip.blank?
    parts = ip.to_s.split(".")
    parts.size == 4 ? (parts.first(3) + [ "x" ]).join(".") : ip.to_s.split(":").first(3).join(":") + ":…"
  end

  def initialize(kind, about, details)
    @kind = kind.to_sym
    @about = about
    @details = details.to_h.compact
  end

  def deliver
    owners = User.where(admin: true).select { |u| AdminRoles.owner?(u) }
    return if owners.empty?

    title = TITLES.fetch(@kind, "Aviso da Central")
    lines = body_lines
    owners.each do |owner|
      AdminAlertMailer.alert(owner.id, title, lines).deliver_later
    rescue StandardError => e
      Rails.logger.error "[AdminSecurityAlert] e-mail falhou: #{e.class}: #{e.message}"
    end
    push(owners, title, lines.first)
  rescue StandardError => e
    Rails.logger.error "[AdminSecurityAlert] #{@kind} falhou: #{e.class}: #{e.message}"
  end

  private

  def body_lines
    who = @about.respond_to?(:display_name) ? "#{@about.display_name} (#{@about.email})" : @about.to_s
    first =
      case @kind
      when :new_device    then "#{who} entrou na Central por um aparelho que ainda não tinha usado."
      when :login_locked  then "A entrada de #{who} travou por 15 minutos depois de 5 tentativas erradas."
      when :price_changed then "#{who} mudou um preço."
      else who
      end
    [ first ] + @details.map { |k, v| "#{k.to_s.tr('_', ' ').capitalize}: #{v}" } +
      [ "Quando: #{I18n.l(Time.current, format: '%d/%m/%Y às %H:%M')}",
        "Se não foi alguém da equipe, entre na Central, remova o acesso em Configurações → Equipe e troque a senha." ]
  end

  def push(owners, title, body)
    sender = BulkPushSender.new(title: title, body: body.to_s.truncate(140), url: "/admin/index.html#logs", tag: "admin-alert-#{@kind}")
    sender.deliver(owners)
  rescue StandardError => e
    Rails.logger.error "[AdminSecurityAlert] push falhou: #{e.class}: #{e.message}"
  ensure
    sender&.close
  end
end
