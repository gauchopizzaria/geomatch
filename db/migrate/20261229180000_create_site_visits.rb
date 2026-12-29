# Visitas do site na Central (etapa 4 do documento "GeoMatch painel do ADM 2").
#
# Contagem com o Ahoy, sem cookies. A visita é reconhecida pelo IP mascarado + navegador
# (o próprio Ahoy faz isso), e NÃO guarda o IP nem o "user agent" completo: as colunas
# ip e user_agent do modelo padrão do Ahoy ficaram de fora de propósito. A cidade vem de
# uma base local (GeoLite2), sem mandar o IP a ninguém.
#
# A contagem começa DESLIGADA (AppConfig "visits_enabled"). Só o dono liga, na tela
# Visitas, depois de atualizar a Política de Privacidade.
#
# Sem estas tabelas o site continua igual: SiteVisits.available? devolve false e nada é
# contado. SQL para rodar à mão em produção (as migrations não rodam sozinhas):
#
#   CREATE TABLE ahoy_visits (
#     id bigserial PRIMARY KEY,
#     visit_token varchar, visitor_token varchar, user_id bigint,
#     referrer text, referring_domain varchar, landing_page text,
#     browser varchar, os varchar, device_type varchar,
#     country varchar, region varchar, city varchar,
#     utm_source varchar, utm_medium varchar, utm_term varchar, utm_content varchar, utm_campaign varchar,
#     source varchar, site_link_id bigint,
#     started_at timestamp(6)
#   );
#   CREATE UNIQUE INDEX index_ahoy_visits_on_visit_token ON ahoy_visits (visit_token);
#   CREATE INDEX index_ahoy_visits_on_visitor_token_and_started_at ON ahoy_visits (visitor_token, started_at);
#   CREATE INDEX index_ahoy_visits_on_started_at ON ahoy_visits (started_at);
#   CREATE INDEX index_ahoy_visits_on_user_id ON ahoy_visits (user_id);
#   CREATE INDEX index_ahoy_visits_on_site_link_id ON ahoy_visits (site_link_id);
#
#   CREATE TABLE ahoy_events (
#     id bigserial PRIMARY KEY,
#     visit_id bigint, user_id bigint,
#     name varchar, properties jsonb, time timestamp(6)
#   );
#   CREATE INDEX index_ahoy_events_on_visit_id ON ahoy_events (visit_id);
#   CREATE INDEX index_ahoy_events_on_user_id ON ahoy_events (user_id);
#   CREATE INDEX index_ahoy_events_on_name_and_time ON ahoy_events (name, time);
#   CREATE INDEX index_ahoy_events_on_time ON ahoy_events (time);
#
#   CREATE TABLE site_links (
#     id bigserial PRIMARY KEY,
#     name varchar NOT NULL, slug varchar NOT NULL, kind varchar NOT NULL DEFAULT 'outro',
#     destination varchar NOT NULL DEFAULT '/', active boolean NOT NULL DEFAULT true,
#     created_by_id bigint,
#     created_at timestamp(6) NOT NULL, updated_at timestamp(6) NOT NULL
#   );
#   CREATE UNIQUE INDEX index_site_links_on_slug ON site_links (slug);
#
#   INSERT INTO schema_migrations (version) VALUES ('20261229180000');
class CreateSiteVisits < ActiveRecord::Migration[8.1]
  def change
    create_table :ahoy_visits do |t|
      t.string :visit_token
      t.string :visitor_token
      t.bigint :user_id

      t.text :referrer
      t.string :referring_domain
      t.text :landing_page

      t.string :browser
      t.string :os
      t.string :device_type

      t.string :country
      t.string :region
      t.string :city

      t.string :utm_source
      t.string :utm_medium
      t.string :utm_term
      t.string :utm_content
      t.string :utm_campaign

      # Origem já classificada na chegada (instagram, google, whatsapp, direct, ad, share, link…)
      t.string :source
      t.bigint :site_link_id

      t.datetime :started_at
    end
    add_index :ahoy_visits, :visit_token, unique: true
    add_index :ahoy_visits, [ :visitor_token, :started_at ]
    add_index :ahoy_visits, :started_at
    add_index :ahoy_visits, :user_id
    add_index :ahoy_visits, :site_link_id

    create_table :ahoy_events do |t|
      t.bigint :visit_id
      t.bigint :user_id
      t.string :name
      t.jsonb :properties
      t.datetime :time
    end
    add_index :ahoy_events, :visit_id
    add_index :ahoy_events, :user_id
    add_index :ahoy_events, [ :name, :time ]
    add_index :ahoy_events, :time

    create_table :site_links do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :kind, null: false, default: "outro"
      t.string :destination, null: false, default: "/"
      t.boolean :active, null: false, default: true
      t.bigint :created_by_id
      t.timestamps
    end
    add_index :site_links, :slug, unique: true
  end
end
