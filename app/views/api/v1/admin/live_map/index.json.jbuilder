# JSON intencionalmente minimalista para performance do mapa.
# Sem nomes, sem fotos — apenas coordenadas e status.
# Posição aproximada por padrão; a exata só com motivo (LiveMapController).

# on_map: está no mapa agora (User.on_map_now, a regra do app). Os demais só vêm com
# ?recent=1 — posição antiga, para ver por onde passaram; não contam em on_map_count.
json.on_map_count @on_map_ids.size
json.count @users.size
json.precision @exact ? "exact" : "approximate"
json.online_window_minutes (User::ONLINE_WINDOW / 60).to_i

json.users @users do |user|
  lat, lng = @exact ? [ user.latitude, user.longitude ] : user.approximate_coordinates
  json.id           user.id
  json.lat          lat
  json.lng          lng
  json.on_map       @on_map_ids.include?(user.id)
  json.is_online    @on_map_ids.include?(user.id) # compatibilidade: online no mapa = no mapa agora
  json.is_invisible user.invisible?
  json.last_seen_at user.last_seen_at&.iso8601
  json.last_location_at user.last_location_updated_at&.iso8601
end
