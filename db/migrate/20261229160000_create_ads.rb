# Item 17 do documento do painel do ADM 2: "Anúncios".
#   ads: o anúncio que o dono sobe na Central (imagem ou vídeo, textos, botões, onde
#     aparece, para quem e quando) e os números dele (vezes que apareceu, toques por botão).
#     A imagem/vídeo fica no Active Storage (has_one_attached :media).
#   users.ad_*: o contador de pessoas passadas no Início ("Dar um oi" + "Pular"), que volta
#     ao zero a cada 5 horas, e quantos anúncios a pessoa já viu nessa janela.
#
# Produção NÃO roda migration sozinha. SQL para rodar no banco:
#
#   CREATE TABLE IF NOT EXISTS ads (
#     id bigserial PRIMARY KEY,
#     brand varchar NOT NULL,
#     title varchar NOT NULL,
#     phrase varchar,
#     highlight varchar,
#     site_url varchar,
#     site_label varchar,
#     instagram varchar,
#     whatsapp varchar,
#     adult boolean NOT NULL DEFAULT false,
#     footer_notice varchar,
#     placement varchar NOT NULL DEFAULT 'home',
#     plan_codes jsonb NOT NULL DEFAULT '["free","plus","gold"]',
#     city varchar,
#     min_age integer,
#     max_age integer,
#     starts_at timestamp(6),
#     ends_at timestamp(6),
#     active boolean NOT NULL DEFAULT true,
#     archived_at timestamp(6),
#     media_kind varchar,
#     video_seconds integer,
#     impressions_count integer NOT NULL DEFAULT 0,
#     site_clicks integer NOT NULL DEFAULT 0,
#     instagram_clicks integer NOT NULL DEFAULT 0,
#     whatsapp_clicks integer NOT NULL DEFAULT 0,
#     share_clicks integer NOT NULL DEFAULT 0,
#     created_by_id bigint,
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   CREATE INDEX IF NOT EXISTS index_ads_on_placement_and_active ON ads (placement, active);
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS ad_swipes_count integer NOT NULL DEFAULT 0;
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS ad_swipes_window_at timestamp(6);
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS ads_shown_count integer NOT NULL DEFAULT 0;
#   INSERT INTO schema_migrations (version) VALUES ('20261229160000') ON CONFLICT DO NOTHING;
class CreateAds < ActiveRecord::Migration[8.1]
  def change
    create_table :ads, if_not_exists: true do |t|
      t.string :brand, null: false
      t.string :title, null: false
      t.string :phrase
      t.string :highlight
      t.string :site_url
      t.string :site_label
      t.string :instagram
      t.string :whatsapp
      t.boolean :adult, null: false, default: false
      t.string :footer_notice
      t.string :placement, null: false, default: "home"
      t.jsonb :plan_codes, null: false, default: %w[free plus gold]
      t.string :city
      t.integer :min_age
      t.integer :max_age
      t.datetime :starts_at
      t.datetime :ends_at
      t.boolean :active, null: false, default: true
      t.datetime :archived_at
      t.string :media_kind
      t.integer :video_seconds
      t.integer :impressions_count, null: false, default: 0
      t.integer :site_clicks, null: false, default: 0
      t.integer :instagram_clicks, null: false, default: 0
      t.integer :whatsapp_clicks, null: false, default: 0
      t.integer :share_clicks, null: false, default: 0
      t.bigint :created_by_id
      t.timestamps
    end
    add_index :ads, [ :placement, :active ], if_not_exists: true

    add_column :users, :ad_swipes_count, :integer, null: false, default: 0, if_not_exists: true
    add_column :users, :ad_swipes_window_at, :datetime, if_not_exists: true
    add_column :users, :ads_shown_count, :integer, null: false, default: 0, if_not_exists: true
  end
end
