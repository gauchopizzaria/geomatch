# Avisos em tempo real do mapa (MapChannel), usados pelo site/iPhone (UsersController) e
# pelo serviço de segundo plano do Android (Api::LocationsController).
module MapBroadcasting
  extend ActiveSupport::Concern

  private

  def build_user_photos_urls(user)
    urls = []
    urls << rails_blob_path(user.avatar, only_path: true) if user.has_real_avatar?
    user.album_photos.each { |p| urls << rails_blob_path(p, only_path: true) }
    urls
  rescue => e
    Rails.logger.error "build_user_photos_urls error for User##{user.id}: #{e.message}"
    []
  end

  # Avisa, em tempo real, só quem está a até 300 m (e não bloqueou nem foi bloqueado)
  # — cada um no seu stream (MapChannel) — e com a posição aproximada, nunca a do GPS.
  def broadcast_map_presence(user, lat, lng)
    return if user.hidden_from_map?

    approx_lat, approx_lng = user.approximate_coordinates
    return if approx_lat.nil?

    recipient_ids = User.near([ lat, lng ], User::MAP_RADIUS_KM)
                        .online_on_map
                        .where.not(id: [ user.id, *user.excluded_user_ids ])
                        .reorder(nil) # o near ordena por "distance", que o pluck descarta
                        .pluck(:id)
    return if recipient_ids.empty?

    payload = {
      action:        "update",
      user_id:       user.id,
      username:      user.first_name, # só o primeiro nome (LGPD)
      lat:           approx_lat,
      lng:           approx_lng,
      avatar_url:    if user.has_real_avatar?
                       rails_blob_path(user.avatar, only_path: true)
                     elsif (first = user.album_photos.first)
                       rails_blob_path(first, only_path: true)
                     end,
      photos_urls:   build_user_photos_urls(user),
      verified:      user.verified?,
      bio:           user.bio,
      city:          user.city,
      gender:        user.gender,
      interested_in: user.public_interested_in, # só com "Mostrar no meu perfil"
      hobbies_list:  user.hobbies_list,
      age:           user.public_age # sem data de nascimento; nil se a idade estiver escondida
    }

    recipient_ids.each { |id| ActionCable.server.broadcast(MapChannel.user_stream(id), payload) }
  end

  # Tira o marcador do mapa de todo mundo (modo oculto ligado / localização desligada)
  def broadcast_map_leave(user)
    ActionCable.server.broadcast("map_updates", { action: "leave", user_id: user.id })
  end
end
