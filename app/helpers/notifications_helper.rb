module NotificationsHelper
  # "~150 m de você" / "~1,2 km de você": distância APROXIMADA (múltiplos de
  # 50 m) entre quem vê e a outra pessoa. Não aparece se faltar localização de
  # alguém ou se a pessoa estiver invisível / tiver desligado o compartilhamento.
  # suffix: false devolve só "~150 m" (pílula dos cards borrados do plano grátis).
  def approx_distance_from_you(viewer, other, suffix: true)
    km = shared_distance_km(viewer, other) or return nil
    label = approx_km_label(km)

    suffix ? "#{label} de você" : label
  end

  # "~150 m" (múltiplos de 50 m) / "~1,2 km" / "~12 km"
  def approx_km_label(km)
    meters = ((km * 1000) / 50.0).round * 50

    if meters < 1000 then "~#{[ meters, 50 ].max} m"
    elsif km < 10    then "~#{('%.1f' % km).tr('.', ',')} km"
    else                  "~#{km.round} km"
    end
  end

  # Card do /lead: dentro do raio do GeoMatch (300 m) diz só "Menos de 300 m de você";
  # mais longe, a distância aproximada acima. Mesmas regras de privacidade.
  def nearby_distance_label(viewer, other)
    km = shared_distance_km(viewer, other) or return nil
    km < 0.3 ? "Menos de 300 m de você" : approx_distance_from_you(viewer, other)
  end

  # Distância em km — nil se faltar localização ou se a pessoa estiver invisível /
  # tiver desligado o compartilhamento
  def shared_distance_km(viewer, other)
    return nil if other.invisible? || !other.sharing_location?
    return nil if [ viewer.latitude, viewer.longitude, other.latitude, other.longitude ].any?(&:blank?)

    Geocoder::Calculations.distance_between(
      [ viewer.latitude, viewer.longitude ], [ other.latitude, other.longitude ], units: :km
    )
  end

  # Preço do painel de upgrade: "R$ 49,90/mês" (ou "a cada N meses").
  def plan_price_per_period(plan)
    months = plan.duration_months.to_i
    months <= 1 ? "#{plan.price.format}/mês" : "#{plan.price.format} a cada #{months} meses"
  end

  # Pílula "Ativa agora" dos cards — só para quem está online e não invisível.
  def online_now_label(user)
    return nil unless user.online? && !user.invisible?

    case user.gender
    when "Mulher" then "Ativa agora"
    when "Homem"  then "Ativo agora"
    else               "Online agora"
    end
  end

  # Foto do card trancado de "Te deram oi" (plano sem see_who_liked_me): uma cópia de
  # 24x30 px gerada no servidor (variante do Active Storage), esticada e borrada no CSS.
  # Nunca devolve a foto original nem um link que leve a ela: a URL é a do arquivo da
  # variante (blob próprio), não a de representação — esta carrega o id do blob original —
  # e com um nome de arquivo fixo (o nome enviado pela pessoa poderia ter o nome dela).
  # Sem foto de verdade ou se a variante falhar (ex.: libvips ausente): nil, e o card
  # mostra só a silhueta.
  LOCKED_PHOTO_SIZE = [ 24, 30 ].freeze

  def locked_photo_url(user)
    attachment = user.has_real_avatar? ? user.avatar : user.album_photos.first
    return nil unless attachment&.variable?

    variant = attachment.variant(resize_to_fill: LOCKED_PHOTO_SIZE, saver: { quality: 40, strip: true })
    image = variant.processed.try(:image)
    return nil unless image&.attached?

    rails_service_blob_path(signed_id: image.blob.signed_id, filename: "oi.jpg")
  rescue StandardError, LoadError => e # LoadError: libvips ausente
    Rails.logger.warn("[Conexoes] foto borrada indisponível para user #{user.id}: #{e.class}: #{e.message.to_s.dup.force_encoding(Encoding::UTF_8).scrub}")
    nil
  end

  # "Faltam 21 h" / "Faltam 40 min" — tempo até o oi vencer (Like#seconds_left).
  def oi_time_left_label(seconds)
    return nil if seconds.nil?
    return "Faltam #{seconds / 3600} h" if seconds >= 3600

    "Faltam #{[ (seconds / 60.0).ceil, 1 ].max} min"
  end

  # Menos de 1 hora: o selo fica vermelho
  def oi_time_urgent?(seconds)
    seconds.present? && seconds < 3600
  end
end
