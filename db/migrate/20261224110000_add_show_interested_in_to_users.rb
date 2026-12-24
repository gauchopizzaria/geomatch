# "Mostrar no meu perfil" para "Quem quero conhecer" (LGPD — pode revelar orientação
# sexual). Desligado por padrão: interested_in só vai a outros usuários quando ligado.
class AddShowInterestedInToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :show_interested_in, :boolean, null: false, default: false
  end
end
