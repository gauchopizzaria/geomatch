# Prova dos aceites e autorizações (LGPD). Só inclusão: retirar uma autorização
# grava uma nova linha com granted = false. Sem chave estrangeira de propósito: a
# prova do aceite continua guardada depois que a conta é excluída (ver Passo 10).
#
# Também separa avisos promocionais dos de serviço (announcements.category).
class CreateUserConsents < ActiveRecord::Migration[8.1]
  def change
    create_table :user_consents do |t|
      t.bigint   :user_id,    null: false
      t.string   :kind,       null: false
      t.string   :version
      t.boolean  :granted,    null: false
      t.string   :ip
      t.string   :user_agent
      t.string   :source
      t.datetime :created_at, null: false
    end
    add_index :user_consents, [ :user_id, :kind, :created_at ]

    add_column :announcements, :category, :string, null: false, default: "promotional"
  end
end
