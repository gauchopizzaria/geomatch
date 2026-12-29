# Uma visita ao site (Ahoy, sem cookies). Não guarda IP nem o navegador completo: ver a
# migration 20261229180000 e SiteVisits.
class Ahoy::Visit < ApplicationRecord
  self.table_name = "ahoy_visits"

  has_many :events, class_name: "Ahoy::Event"
  belongs_to :user, optional: true
  belongs_to :site_link, optional: true
end
