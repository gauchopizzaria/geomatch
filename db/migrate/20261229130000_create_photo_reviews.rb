# Filtro de fotos (item 11 do documento do painel do ADM 2). Uma linha por foto
# conferida pela Amazon Rekognition: a nota, as etiquetas e o destino (liberada, fila
# do Samuel, barrada ou esperando a Amazon voltar).
#
# Produção NÃO roda migration sozinha. SQL para rodar no banco:
#
#   CREATE TABLE IF NOT EXISTS photo_reviews (
#     id bigserial PRIMARY KEY,
#     user_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
#     kind varchar NOT NULL,
#     status varchar NOT NULL DEFAULT 'pending',
#     source varchar NOT NULL DEFAULT 'upload',
#     blob_id bigint,
#     score numeric(5,2),
#     labels jsonb NOT NULL DEFAULT '[]',
#     details jsonb NOT NULL DEFAULT '{}',
#     attempts integer NOT NULL DEFAULT 0,
#     scanned_at timestamp(6),
#     appealed_at timestamp(6),
#     reviewed_by_id bigint,
#     reviewed_at timestamp(6),
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   CREATE INDEX IF NOT EXISTS index_photo_reviews_on_status_and_created_at ON photo_reviews (status, created_at);
#   CREATE INDEX IF NOT EXISTS index_photo_reviews_on_user_id ON photo_reviews (user_id);
#   CREATE INDEX IF NOT EXISTS index_photo_reviews_on_blob_id ON photo_reviews (blob_id);
#   INSERT INTO schema_migrations (version) VALUES ('20261229130000') ON CONFLICT DO NOTHING;
class CreatePhotoReviews < ActiveRecord::Migration[8.1]
  def change
    create_table :photo_reviews, if_not_exists: true do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: true
      t.string   :kind,   null: false
      t.string   :status, null: false, default: "pending"
      t.string   :source, null: false, default: "upload"
      t.bigint   :blob_id
      t.decimal  :score, precision: 5, scale: 2
      t.jsonb    :labels,  null: false, default: []
      t.jsonb    :details, null: false, default: {}
      t.integer  :attempts, null: false, default: 0
      t.datetime :scanned_at
      t.datetime :appealed_at
      t.bigint   :reviewed_by_id
      t.datetime :reviewed_at
      t.timestamps
    end
    add_index :photo_reviews, [ :status, :created_at ], if_not_exists: true
    add_index :photo_reviews, :blob_id, if_not_exists: true
  end
end
