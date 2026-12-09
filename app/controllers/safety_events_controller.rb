# POST /safety_events { kind: share_location|panic, had_location } — a Central de Segurança
# do app avisa que foi usada (sem destinatário nem conteúdo), para os números da tela
# Segurança da Central de administração. Chamado por safety_center_controller.js.
class SafetyEventsController < ApplicationController
  before_action :authenticate_user!

  def create
    kind = params[:kind].to_s
    return head :unprocessable_entity unless SafetyEvent::KINDS.include?(kind)

    SafetyEvent.create!(user: current_user, kind: kind, city: current_user.city,
                        had_location: ActiveModel::Type::Boolean.new.cast(params[:had_location]) == true)
    head :no_content
  end
end
