# Suporte à nova Central de administração (public/admin/index.html — fonte em admin_central/):
#   - app_configs: regras editáveis pelo painel sem deploy (taxas e limites dos Mimos,
#     categorias do catálogo, configurações do app). Valor em jsonb.
#   - mimo_items.featured / archived_at: destaque e remoção suave (o histórico de envios
#     continua apontando para o item).
#   - announcements: segmento (cidade, plano, gênero, sumidos há), link de abertura e
#     agendamento — a tela "Comunicação" da Central usa os Avisos.
#   - profile_questions: perguntas do perfil editáveis (antes só a lista fixa em ProfilePrompt).
#   - safety_events: uso da Central de Segurança (compartilhar local / Modo Pânico), sem
#     destinatário nem conteúdo — só para os números da tela Segurança.
class AddAdminCentralSupport < ActiveRecord::Migration[8.1]
  def change
    create_table :app_configs do |t|
      t.string :key, null: false
      t.jsonb  :value, null: false, default: {}
      t.timestamps
    end
    add_index :app_configs, :key, unique: true

    add_column :mimo_items, :featured, :boolean, null: false, default: false
    add_column :mimo_items, :archived_at, :datetime

    add_column :announcements, :segment, :jsonb, null: false, default: {}
    add_column :announcements, :scheduled_at, :datetime

    create_table :profile_questions do |t|
      t.string  :key, null: false
      t.string  :text, null: false
      t.string  :category, null: false, default: "Personalidade"
      t.boolean :gold_only, null: false, default: false
      t.boolean :active, null: false, default: true
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :profile_questions, :key, unique: true

    create_table :safety_events do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string   :kind, null: false # share_location, panic
      t.boolean  :had_location, null: false, default: false
      t.string   :city
      t.datetime :followed_up_at
      t.references :followed_up_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :created_at, null: false
    end
    add_index :safety_events, [ :kind, :created_at ]
  end
end
