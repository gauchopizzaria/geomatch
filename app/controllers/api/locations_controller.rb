# POST /api/atualizar_localizacao — posição enviada pelo serviço de segundo plano do
# app Android (window.Android.iniciarRastreioSegundoPlano(userId, apiToken), em
# live_location.js e map_3d.js).
#
# Exige "Authorization: Bearer <apiToken>" (o JWT da meta api-token, JwtService) e usa
# sempre o usuário do token: o user_id enviado é ignorado. Antes qualquer pessoa
# mudava a posição de qualquer usuário só com o número dele.
#
# Sem token, token inválido/expirado, usuário apagado ou banido → 401 com a mesma
# mensagem (não revela se a conta existe).
class Api::LocationsController < ApplicationController
  include MapBroadcasting

  # Chamada do app nativo, sem cookie de sessão
  skip_before_action :verify_authenticity_token

  # Muitas pessoas podem sair pelo mesmo IP (rede da operadora, Wi-Fi público): o teto
  # por IP é folgado; o por usuário segura um aparelho/token enlouquecido. O app manda
  # bem menos que isso (filtra ruído de GPS e só envia quando há deslocamento).
  RATE_PER_IP   = 300
  RATE_PER_USER = 60

  rate_limit to: RATE_PER_IP, within: 1.minute, by: -> { request.remote_ip },
             with: -> { render json: { status: "erro", message: "Muitas requisições" }, status: :too_many_requests },
             name: "location-ip"
  before_action :authenticate_location_user!
  rate_limit to: RATE_PER_USER, within: 1.minute, by: -> { @location_user.id },
             with: -> { render json: { status: "erro", message: "Muitas requisições" }, status: :too_many_requests },
             name: "location-user"

  def update
    user = @location_user

    if user.hidden_from_map?
      # Modo oculto ou localização desligada (tela Privacidade): não grava a posição
      return render json: { status: "sucesso", message: "Localização não compartilhada" }, status: :ok
    end

    lat, lng = coordinates
    unless lat
      return render json: { status: "erro", message: "Coordenadas inválidas" }, status: :unprocessable_entity
    end

    # update_columns, como em UsersController#update_location: sem validações nem geocode.
    # Um dado antigo fora do padrão no perfil não pode impedir a posição de ser gravada.
    # A hora vai junto mesmo com a posição repetida (quem está parado continua "de agora").
    now = Time.current
    user.update_columns(latitude: lat, longitude: lng, last_seen_at: now, last_location_updated_at: now)
    # O pin anda na hora no mapa de quem está perto
    broadcast_map_presence(user, lat, lng)
    render json: { status: "sucesso", message: "Localização atualizada com sucesso" }, status: :ok
  end

  private

  def authenticate_location_user!
    token = request.headers["Authorization"].to_s[/\ABearer\s+(\S+)\z/, 1]
    return unauthorized! if token.blank?

    payload = JwtService.decode(token)
    user = User.find_by(id: payload[:sub])
    return unauthorized! if user.nil? || user.banned?

    @location_user = user
  rescue JWT::DecodeError # inclui JWT::ExpiredSignature
    unauthorized!
  end

  def unauthorized!
    render json: { status: "erro", message: "Não autorizado" }, status: :unauthorized
  end

  # [lat, lng] válidos ou nil: números, dentro da faixa e diferentes de 0,0 (o GPS
  # devolve 0,0 quando ainda não tem posição)
  def coordinates
    lat = Float(params[:latitude].to_s, exception: false)
    lng = Float(params[:longitude].to_s, exception: false)
    return nil if lat.nil? || lng.nil?
    return nil unless lat.between?(-90, 90) && lng.between?(-180, 180)
    return nil if lat.zero? && lng.zero?

    [ lat, lng ]
  end
end
