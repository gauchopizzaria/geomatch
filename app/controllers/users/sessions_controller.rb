class Users::SessionsController < Devise::SessionsController
  skip_before_action :verify_authenticity_token, only: :destroy
  before_action -> { page_seo("Entrar no GeoMatch", "Entre na sua conta do GeoMatch e veja quem está perto de você agora.") },
                only: :new

  # A trava vem antes de tudo: os before_action do ApplicationController chamam
  # user_signed_in?, que já tentaria entrar com o e-mail e a senha do formulário.
  prepend_before_action :check_login_lock!, only: :create

  # Entrar. 5 senhas erradas seguidas para o mesmo e-mail travam a entrada por 15
  # minutos (LoginThrottle, item 8 do documento do painel). Acertar zera a conta.
  def create
    email = login_email
    self.resource = warden.authenticate(auth_options)
    unless resource
      LoginThrottle.failure!(email, ip: request.remote_ip, where: "site")
      # Devolve ao Devise, que mostra "E-mail ou senha inválidos" como antes
      throw :warden, auth_options
    end

    LoginThrottle.reset!(email)
    set_flash_message!(:notice, :signed_in)
    sign_in(resource_name, resource)
    yield resource if block_given?
    respond_with resource, location: after_sign_in_path_for(resource)
  end

  # Sair. O JS (logout_sheet_controller.js) para o rastreio nativo antes e manda:
  #   platform — "ios" | "android" | "web": de qual aparelho a pessoa está saindo
  #   endpoint — inscrição Web Push deste navegador (se houver)
  # Só os tokens de notificação DESTE aparelho são removidos. Sem platform (versões
  # antigas, botão do cabeçalho) segue como antes: apaga o token do iPhone.
  def destroy
    if current_user
      # 1. Remove o marcador do mapa de todos os clientes conectados imediatamente.
      ActionCable.server.broadcast("map_updates", {
        action:  "leave",
        user_id: current_user.id
      })

      # 2. Apaga as coordenadas do banco para que o usuário não reapareça em
      #    localização antiga caso outro usuário recarregue o mapa antes de logar novamente.
      current_user.update_columns(
        { latitude: nil, longitude: nil, last_location_updated_at: nil }.merge(device_token_columns)
      )

      # 3. Web Push deste navegador
      if params[:endpoint].present?
        current_user.push_subscriptions.where(endpoint: params[:endpoint].to_s).delete_all
      end
    end

    sign_out current_user
    respond_to do |format|
      format.json { render json: { success: true }, status: :ok }
      format.any  { redirect_to root_path, status: :see_other }
    end
  end

  private

  def login_email
    params.dig(:user, :email).to_s.downcase.strip
  end

  def check_login_lock!
    return unless LoginThrottle.locked?(login_email)

    flash[:alert] = LoginThrottle::LOCKED_MESSAGE
    redirect_to new_user_session_path, status: :see_other
  end

  # Sem isso a conta que saiu continua recebendo notificações neste aparelho (o app,
  # já deslogado, não consegue apagar)
  def device_token_columns
    case params[:platform].to_s
    when "ios"     then { apns_token: nil }
    when "android" then { fcm_token: nil }
    when "web"     then {}
    else                { apns_token: nil }
    end
  end
end
