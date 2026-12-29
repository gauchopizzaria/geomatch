# "Mandar para a pessoa" vira opcional por anúncio (documento "Lógica dos anúncios", item 5):
# só aparece nos Mimos e só se o dono marcar na Central. Os anúncios que já existem ficam com
# o botão (como estavam); os novos nascem sem ele. Sem esta coluna, vale o comportamento antigo.
#
# Em produção as migrations não rodam sozinhas. SQL equivalente (PostgreSQL):
#
#   ALTER TABLE ads ADD COLUMN share_button boolean NOT NULL DEFAULT true;
#   ALTER TABLE ads ALTER COLUMN share_button SET DEFAULT false;
#   INSERT INTO schema_migrations (version) VALUES ('20261229200000');
class AddShareButtonToAds < ActiveRecord::Migration[8.1]
  def up
    add_column :ads, :share_button, :boolean, null: false, default: true
    change_column_default :ads, :share_button, from: true, to: false
  end

  def down
    remove_column :ads, :share_button
  end
end
