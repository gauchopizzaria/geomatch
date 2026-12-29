# O que aconteceu numa visita: página vista, seção, rolagem, tempo, clique, vídeo e
# compartilhamento. Os nomes aceitos estão em SiteVisits::EVENTS.
class Ahoy::Event < ApplicationRecord
  include Ahoy::QueryMethods

  self.table_name = "ahoy_events"

  belongs_to :visit
  belongs_to :user, optional: true
end
