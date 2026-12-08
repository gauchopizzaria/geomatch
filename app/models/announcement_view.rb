# Quem já viu (e fechou) a folha "Novidade" de um aviso — ela não aparece de novo.
class AnnouncementView < ApplicationRecord
  belongs_to :announcement
  belongs_to :user
end
