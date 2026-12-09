json.stats do
  json.pending  @stats[:pending]
  json.resolved @stats[:resolved]
  json.banned   @stats[:banned]
  json.median_response_hours @stats[:median_response_hours]
end

json.by_category @by_category

json.pagination do
  json.current_page @pagination[:current_page]
  json.total_pages  @pagination[:total_pages]
  json.total_count  @pagination[:total_count]
end

json.reports @reports do |r|
  json.id          r.id
  json.description r.description
  json.category    r.category || 'other'
  json.resolved    r.resolved?
  json.resolved_at r.resolved_at&.iso8601
  json.created_at  r.created_at.iso8601
  if r.reporter
    json.reporter do
      json.id    r.reporter.id
      json.name  r.reporter.display_name
      json.email r.reporter.email
    end
  else
    json.reporter nil
  end
  # Perfil denunciado ("Sobre quem?") — nil se não indicado ou se a coluna ainda não existir
  reported = r.has_attribute?(:reported_user_id) ? r.reported_user : nil
  if reported
    json.reported_user do
      json.id   reported.id
      json.name reported.display_name
    end
    json.reported do
      json.id            reported.id
      json.name          reported.display_name
      json.email         reported.email
      json.banned        reported.banned?
      json.reports_count @reports_against[reported.id].to_i
    end
  else
    json.reported_user nil
    json.reported nil
  end
  json.photos r.photos.attached? ? r.photos.count : 0
end
