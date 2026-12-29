# Itens 2 e 6 do documento do painel do ADM 2: o app conta ao abrir qual é o aparelho,
# a versão do app e a permissão de localização que está valendo no celular (a pessoa
# pode mudar nos ajustes do aparelho sem avisar a GeoMatch). A Central mostra isso e o
# servidor compara a versão com a mínima (aviso de atualização).
#
# Produção NÃO roda migration sozinha. SQL para rodar no banco:
#
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS app_platform varchar;
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS app_version varchar;
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS device_location_permission varchar;
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS app_state_at timestamp(6);
#   INSERT INTO schema_migrations (version) VALUES ('20261229140000') ON CONFLICT DO NOTHING;
class AddAppStateToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :app_platform, :string, if_not_exists: true
    add_column :users, :app_version, :string, if_not_exists: true
    add_column :users, :device_location_permission, :string, if_not_exists: true
    add_column :users, :app_state_at, :datetime, if_not_exists: true
  end
end
