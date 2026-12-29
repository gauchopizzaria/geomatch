# GET /l/:slug — link de divulgação criado na tela Visitas ("Outdoor Salvador", "Bio do
# Instagram"). Leva para a página escolhida com a marca do link (SiteLink#redirect_path);
# a visita que nasce lá fica ligada ao link. Link inexistente, desligado ou sem a tabela
# ainda: vai para a página inicial.
class SiteLinksController < ApplicationController
  skip_before_action :authenticate_user!, raise: false

  def show
    link = SiteLink.available? ? SiteLink.active.find_by(slug: params[:slug].to_s.downcase) : nil
    redirect_to(link ? link.redirect_path : root_path, status: :found)
  end
end
