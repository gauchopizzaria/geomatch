# POST /app/estado — o app (ou o site) conta, ao abrir, o aparelho, a versão e a
# permissão de localização do celular (itens 2 e 6 do painel; app_state.js). Responde
# com o aviso de atualização, se a versão estiver abaixo da mínima ou da mais nova.
# Funciona também sem login (o aviso de versão aparece na tela de entrar).
class AppStatesController < ApplicationController
  skip_before_action :require_onboarding!, raise: false
  skip_before_action :require_current_legal_consent!, raise: false

  rate_limit to: 30, within: 1.minute, by: -> { request.remote_ip },
             with: -> { head :too_many_requests }, name: "app-state"

  def create
    platform = params[:platform].to_s
    AppState.record!(current_user, platform: platform, version: params[:version], permission: params[:permission]) if user_signed_in?
    render json: { notice: AppState.notice(platform: platform, version: params[:version]) }
  end
end
