class PublicController < ApplicationController
  def landing
      redirect_to discover_3d_path if user_signed_in?
  end

  # /privacy virou redirecionamento 301 para /politica-de-privacidade (config/routes.rb):
  # a Política é uma só, em pages/privacy.html.erb.
end