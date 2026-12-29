# Visitas do site (etapa 4 do painel ADM 2). Regras em app/services/site_visits.rb.
#
# Sem cookies de rastreio (a visita é reconhecida pelo IP mascarado + navegador), sem
# guardar o IP, sem robôs/monitores/equipe e só quando a contagem estiver ligada na
# Central. Nada é contado fora das páginas do site: as visitas nascem só quando uma
# página do site ou o navegador manda um evento (:when_needed).
class Ahoy::Store < Ahoy::DatabaseStore
  # Origem (Instagram, Google, link de divulgação…) e cidade aproximada, na chegada
  def track_visit(data)
    super(data.merge(SiteVisits.visit_extras(data, request)))
  end
end

Ahoy.cookies = :none
Ahoy.server_side_visits = :when_needed
Ahoy.mask_ips = true
Ahoy.geocode = false
Ahoy.track_bots = false
Ahoy.api = false
Ahoy.visit_duration = 30.minutes
Ahoy.exclude_method = ->(controller, request) { SiteVisits.exclude?(controller, request) }
Ahoy.quiet = true
