# JSON intencionalmente minimalista para performance do mapa.
# Sem nomes, sem fotos — apenas coordenadas e status.
# Posição aproximada por padrão; a exata só com motivo (LiveMapController).

json.count @users.size
json.precision @exact ? "exact" : "approximate"

json.users @users do |user|
  lat, lng = @exact ? [ user.latitude, user.longitude ] : user.approximate_coordinates
  json.id           user.id
  json.lat          lat
  json.lng          lng
  json.is_online    user.last_seen_at.present? && user.last_seen_at > 2.minutes.ago
  json.is_invisible user.invisible?
  json.last_seen_at user.last_seen_at&.iso8601
end
