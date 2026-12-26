# "Oi" e "conexão" (documento "passo a passo das telas novas", passos 2 e 4).
#
# likes.expires_at — o oi vale 24 horas (Like::OI_DURATION). Recusa (is_like false) e oi
#   que já virou conexão ficam com expires_at vazio. As curtidas antigas sem conexão
#   ganham prazo de 24 horas a partir de quando foram dadas (quase todas já vencem).
# matches.place_kind / place_name — o laço de lugar do aviso "Vocês se conectaram"
#   (Match#remember_place): nearby (menos de 300 m), neighborhood, city ou state, e o
#   nome do lugar tirado da posição atual dos dois, nunca do endereço do cadastro.
#
# Sem esta migration o app segue funcionando: o oi não vence (como a curtida de hoje) e
# o aviso mostra só "Vocês se conectaram" (Like.expiry?, Match.place_link?).
class AddOiExpiryAndConnectionPlace < ActiveRecord::Migration[8.1]
  def up
    add_column :likes, :expires_at, :datetime
    add_index  :likes, [ :liked_id, :expires_at ]

    execute <<~SQL
      UPDATE likes
         SET expires_at = likes.created_at + INTERVAL '24 hours'
       WHERE (likes.is_like IS NULL OR likes.is_like = TRUE)
         AND NOT EXISTS (
           SELECT 1 FROM matches m
            WHERE (m.user_id = likes.liker_id AND m.matched_user_id = likes.liked_id)
               OR (m.user_id = likes.liked_id AND m.matched_user_id = likes.liker_id)
         );
    SQL

    add_column :matches, :place_kind, :string
    add_column :matches, :place_name, :string
  end

  def down
    remove_column :matches, :place_name
    remove_column :matches, :place_kind
    remove_index  :likes, [ :liked_id, :expires_at ]
    remove_column :likes, :expires_at
  end
end
