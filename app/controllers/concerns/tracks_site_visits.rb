# Conta a página como visita do site (Ahoy, sem cookies) e liga o contador de seções,
# rolagem, tempo, cliques, vídeo e compartilhamentos (shared/_site_stats). Só faz algo com
# a contagem ligada na Central; qualquer erro é engolido (SiteVisits.track_page!).
#
#   class PagesController < ApplicationController
#     include TracksSiteVisits
#     tracks_site_visits only: %i[landing terms]
#   end
module TracksSiteVisits
  extend ActiveSupport::Concern

  class_methods do
    # Só conta quem não entrou na conta: quem já usa o app não é visita do site. A prévia
    # do Editar site (?site_preview=) também não conta.
    def tracks_site_visits(**options)
      before_action :track_site_visit, **options, unless: -> { user_signed_in? || params[:site_preview].present? }
    end
  end

  private

  def track_site_visit
    @site_stats = SiteVisits.track_page!(self)
  end
end
