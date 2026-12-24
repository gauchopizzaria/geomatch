class PublicController < ApplicationController
  def landing
      redirect_to discover_3d_path if user_signed_in?
  end

  def privacy
    # Renderiza a política de privacidade
  end
end