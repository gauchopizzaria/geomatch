# POST /site/evento — o que o navegador conta numa página do site: seção vista, rolagem,
# tempo, clique (baixar, criar conta, Plus, Gold), vídeo e compartilhamento.
# Mandado por navigator.sendBeacon (site_stats_controller.js); responde sempre 204 e
# descarta o que não estiver na lista de SiteVisits.
#
# Sem token CSRF: só grava números anônimos (nada da conta muda) e a página pode estar em
# cache. Limite por IP contra enxurrada.
class SiteEventsController < ApplicationController
  skip_forgery_protection
  skip_before_action :authenticate_user!, raise: false

  rate_limit to: 120, within: 1.minute, by: -> { request.remote_ip }, with: -> { head :too_many_requests }

  def create
    name = params[:name].to_s
    if SiteVisits::EVENTS.include?(name) && name != "$view" # a página vista é contada no servidor
      props = params.permit(:page, :section, :depth, :seconds, :target, :video, :channel).to_h
      props["action"] = params[:act].to_s if params.key?(:act) # "action" é nome reservado do Rails
      SiteVisits.record!(self, name, props)
    end
    head :no_content
  end
end
