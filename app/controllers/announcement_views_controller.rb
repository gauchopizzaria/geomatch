# A pessoa fechou a folha "Novidade" de um aviso em massa (Announcement): grava que
# viu, para a folha não voltar. Chamado pelo announcement_sheet_controller.js.
class AnnouncementViewsController < ApplicationController
  before_action :authenticate_user!

  def create
    announcement = Announcement.find_by(id: params[:id])
    return head :not_found unless announcement

    AnnouncementView.insert_all(
      [ { announcement_id: announcement.id, user_id: current_user.id, created_at: Time.current } ],
      unique_by: %i[user_id announcement_id]
    )
    head :no_content
  end
end
