# "Fotos em análise" (item 11 do painel): a pessoa vê as fotos que o filtro segurou
# ou barrou nos últimos 30 dias e pede revisão quando acha que foi engano.
class PhotoReviewsController < ApplicationController
  before_action :authenticate_user!

  def index
    @reviews = if PhotoReview.available?
      PhotoReview.where(user: current_user, source: "upload").where(created_at: PhotoReview::APPEAL_DAYS.days.ago..)
                 .order(created_at: :desc).limit(30).to_a
    else
      []
    end
  end

  # POST /fotos/analise/:id/revisao
  def appeal
    review = PhotoReview.available? && PhotoReview.find_by(id: params[:id], user: current_user)
    if review&.appeal!
      flash[:notice] = "Pedido enviado. A equipe confere a foto e você recebe um aviso."
    else
      flash[:alert] = "Não dá para pedir revisão desta foto."
    end
    redirect_to photo_reviews_path, status: :see_other
  end
end
