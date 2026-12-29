# Editar site (etapa 5 do painel ADM 2): versões do conteúdo da página inicial e as fotos e
# vídeos enviados pela Central. Sem estas tabelas a página inicial continua com os textos de
# sempre (config/site_content.json) e a tela Editar site avisa que falta rodar o SQL.
#
# Em produção as migrations não rodam sozinhas. SQL equivalente (PostgreSQL):
#
#   CREATE TABLE site_versions (
#     id bigserial PRIMARY KEY,
#     status varchar NOT NULL DEFAULT 'draft',
#     content jsonb NOT NULL DEFAULT '{}',
#     note varchar,
#     created_by_id bigint,
#     updated_by_id bigint,
#     published_by_id bigint,
#     published_at timestamp(6),
#     restored_from_id bigint,
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   CREATE INDEX index_site_versions_on_status_and_published_at ON site_versions (status, published_at);
#   CREATE UNIQUE INDEX index_site_versions_one_draft ON site_versions (status) WHERE status = 'draft';
#   CREATE UNIQUE INDEX index_site_versions_one_published ON site_versions (status) WHERE status = 'published';
#
#   CREATE TABLE site_assets (
#     id bigserial PRIMARY KEY,
#     kind varchar NOT NULL,
#     width integer,
#     height integer,
#     byte_size bigint,
#     original_filename varchar,
#     created_by_id bigint,
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   CREATE INDEX index_site_assets_on_kind ON site_assets (kind);
#
#   INSERT INTO schema_migrations (version) VALUES ('20261229190000');
class CreateSiteEditor < ActiveRecord::Migration[8.1]
  def change
    create_table :site_versions do |t|
      t.string :status, null: false, default: "draft"
      t.jsonb :content, null: false, default: {}
      t.string :note
      t.bigint :created_by_id
      t.bigint :updated_by_id
      t.bigint :published_by_id
      t.datetime :published_at
      t.bigint :restored_from_id
      t.timestamps
    end
    add_index :site_versions, %i[status published_at]
    add_index :site_versions, :status, unique: true, where: "status = 'draft'", name: "index_site_versions_one_draft"
    add_index :site_versions, :status, unique: true, where: "status = 'published'", name: "index_site_versions_one_published"

    create_table :site_assets do |t|
      t.string :kind, null: false
      t.integer :width
      t.integer :height
      t.bigint :byte_size
      t.string :original_filename
      t.bigint :created_by_id
      t.timestamps
    end
    add_index :site_assets, :kind
  end
end
