# Avisos em massa do painel admin (/admin/avisos): uma mensagem para todas as contas
# quando lançamos uma atualização. Vai por push (iPhone, Android, navegador) e aparece
# no app como a folha "Novidade" — uma vez por pessoa (announcement_views).
class CreateAnnouncements < ActiveRecord::Migration[8.1]
  def change
    create_table :announcements do |t|
      t.string   :title, null: false
      t.text     :body, null: false
      t.string   :link_url
      t.string   :link_label
      t.boolean  :send_push, null: false, default: true
      t.boolean  :show_in_app, null: false, default: true
      t.string   :status, null: false, default: "sending"
      t.references :sent_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :sent_at
      t.datetime :finished_at
      t.integer  :recipients_count, null: false, default: 0
      t.integer  :push_recipients_count, null: false, default: 0
      t.integer  :push_delivered_count, null: false, default: 0
      t.integer  :push_failed_count, null: false, default: 0
      t.integer  :push_batches_total, null: false, default: 0
      t.integer  :push_batches_done, null: false, default: 0
      t.timestamps
    end
    add_index :announcements, :sent_at

    create_table :announcement_views do |t|
      t.references :announcement, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :created_at, null: false
    end
    add_index :announcement_views, [ :user_id, :announcement_id ], unique: true
  end
end
