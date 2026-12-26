# frozen_string_literal: true

# Laço de lugar do aviso "Vocês se conectaram" (passo 4 do documento das telas novas).
# Calculado uma vez, quando os dois dão oi (LikesController), e guardado no Match
# (place_kind / place_name).
#
#   nearby        "Vocês estão a menos de 300 metros"   (nome: nenhum)
#   neighborhood  "Vocês estão no mesmo bairro hoje"    ("Barra, Salvador")
#   city          "Vocês estão na mesma cidade hoje"    ("Salvador, BA")
#   state         "Vocês estão no mesmo estado hoje"    ("Bahia")
#   nil           só "Vocês se conectaram"
#
# Privacidade:
#   - nunca usa o endereço do cadastro (neighborhood/city/state do perfil podem revelar
#     onde a pessoa mora): bairro, cidade e estado saem da posição ATUAL;
#   - só com os dois compartilhando a localização, fora do modo oculto, e com posição
#     recebida nas últimas FRESH_FOR (posição de ontem não vale "menos de 300 m");
#   - a consulta usa approximate_coordinates (a mesma posição aproximada do mapa).
#
# A consulta ao Nominatim (config/initializers/geocoder.rb, que tem limite de uso) fica
# em cache por quadrícula e tem prazo curto: falhou ou demorou, o aviso fica genérico.
# Se o volume crescer, dá para trocar por Mapbox, que o app já usa.
class ConnectionPlace
  NEARBY_M     = 300
  FRESH_FOR    = 24.hours
  LOOKUP_LIMIT = 2.5 # segundos
  CACHE_FOR    = 12.hours

  Result = Struct.new(:kind, :name, keyword_init: true)

  def self.resolve(user_a, user_b)
    new(user_a, user_b).resolve
  end

  # A posição da pessoa conta como "de agora"? (também usada pela busca por distância)
  def self.fresh_position?(user, now = Time.current)
    user.latitude.present? && user.longitude.present? &&
      user.respond_to?(:last_location_updated_at) && user.last_location_updated_at.present? &&
      user.last_location_updated_at >= now - FRESH_FOR
  end

  def initialize(user_a, user_b)
    @a = user_a
    @b = user_b
  end

  def resolve
    return nil unless shareable?(@a) && shareable?(@b)
    return Result.new(kind: "nearby") if distance_m < NEARBY_M

    place_a = lookup(@a)
    place_b = lookup(@b)
    return nil unless place_a && place_b

    compare(place_a, place_b)
  rescue StandardError => e
    Rails.logger.warn "[ConnectionPlace] #{e.class}: #{e.message}"
    nil
  end

  private

  def shareable?(user)
    user.sharing_location? && !user.invisible? && self.class.fresh_position?(user)
  end

  def distance_m
    Geocoder::Calculations.distance_between([ @a.latitude, @a.longitude ], [ @b.latitude, @b.longitude ], units: :km) * 1000
  end

  def compare(pa, pb)
    same_state = present_and_equal?(pa[:state], pb[:state])
    same_city  = same_state && present_and_equal?(pa[:city], pb[:city])

    if same_city && present_and_equal?(pa[:neighborhood], pb[:neighborhood])
      Result.new(kind: "neighborhood", name: "#{pa[:neighborhood]}, #{pa[:city]}")
    elsif same_city
      Result.new(kind: "city", name: [ pa[:city], pa[:uf] ].compact_blank.join(", "))
    elsif same_state
      Result.new(kind: "state", name: pa[:state])
    end
  end

  def present_and_equal?(x, y)
    x.present? && y.present? && I18n.transliterate(x.to_s).casecmp?(I18n.transliterate(y.to_s))
  end

  # Bairro, cidade e estado da posição aproximada, em cache por quadrícula (~1 km)
  def lookup(user)
    lat, lng = user.approximate_coordinates
    return nil unless lat

    key = "connection_place/v1/#{lat.round(2)}/#{lng.round(2)}"
    cached = Rails.cache.read(key)
    return cached if cached

    result = Timeout.timeout(LOOKUP_LIMIT) { Geocoder.search([ lat, lng ]).first }
    return nil unless result

    place = {
      neighborhood: result.try(:suburb).presence || result.try(:neighbourhood).presence,
      city:         result.try(:city).presence,
      state:        result.try(:state).presence,
      uf:           uf_from(result)
    }
    Rails.cache.write(key, place, expires_in: CACHE_FOR)
    place
  rescue Timeout::Error
    nil
  end

  # Nominatim: "ISO3166-2-lvl4" => "BR-BA"
  def uf_from(result)
    data = result.respond_to?(:address_data) ? result.address_data : {}
    code = data.is_a?(Hash) ? data["ISO3166-2-lvl4"].to_s : ""
    code.split("-").last if code.start_with?("BR-")
  end
end
