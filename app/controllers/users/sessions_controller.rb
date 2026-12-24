class Users::SessionsController < Devise::SessionsController
  skip_before_action :verify_authenticity_token, only: :destroy
  before_action -> { page_seo("Entrar no GeoMatch", "Entre na sua conta do GeoMatch e veja quem está perto de você agora.") },
                only: :new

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
