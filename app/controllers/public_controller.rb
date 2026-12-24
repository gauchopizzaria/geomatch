class PublicController < ApplicationController
  def landing
      redirect_to discover_3d_path if user_signed_in?
  end

  def privacy
    # Renderiza a política de privacidade
    page_seo(PagesController::PRIVACY_TITLE, PagesController::PRIVACY_DESCRIPTION)
  end
end