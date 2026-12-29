# Item 16 do documento do painel do ADM 2: Mimo com foto e voucher de parceiro.
#   partners: a loja parceira (nome, tipo, cidade, contato, situação) e o acesso da página
#     da loja (/loja): código de acesso guardado só como resumo (digest).
#   mimo_items.*: o que a pessoa recebe (reward_kind: balance = saldo, como hoje; voucher =
#     produto na loja), parceiro, quanto ele recebe, validade, como retirar, quantidade
#     máxima, o que acontece se vencer e de onde vêm os códigos (GeoMatch ou lista da loja).
#     A foto fica no Active Storage (MimoItem has_one_attached :photo), com o emoji de reserva.
#   vouchers: um por Mimo pago (UUID, como as tabelas de dinheiro). Código que vale uma vez.
#   partner_codes: lista de códigos mandada pela loja (quando acabar, o mimo sai do app).
#
# Tudo nasce DESLIGADO (AppConfig vouchers_enabled = false): os Termos (9.1 e 9.2) precisam
# mudar antes. Sem as tabelas, os mimos continuam só com saldo.
#
# Produção NÃO roda migration sozinha. SQL para rodar no banco:
#
#   CREATE TABLE IF NOT EXISTS partners (
#     id bigserial PRIMARY KEY,
#     name varchar NOT NULL,
#     kind varchar,
#     city varchar,
#     contact varchar,
#     status varchar NOT NULL DEFAULT 'active',
#     access_code_digest varchar,
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS reward_kind varchar NOT NULL DEFAULT 'balance';
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS partner_id bigint;
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS partner_payout_cents integer;
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS voucher_valid_days integer;
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS redeem_instructions text;
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS max_quantity integer;
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS expiry_action varchar NOT NULL DEFAULT 'balance';
#   ALTER TABLE mimo_items ADD COLUMN IF NOT EXISTS codes_source varchar NOT NULL DEFAULT 'geomatch';
#   CREATE TABLE IF NOT EXISTS vouchers (
#     id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
#     mimo_transaction_id uuid NOT NULL,
#     mimo_item_id bigint NOT NULL,
#     partner_id bigint NOT NULL,
#     sender_id bigint,
#     receiver_id bigint,
#     code varchar NOT NULL,
#     status varchar NOT NULL DEFAULT 'issued',
#     expires_at timestamp(6),
#     redeemed_at timestamp(6),
#     expiry_warned_at timestamp(6),
#     resolved_at timestamp(6),
#     resolution varchar,
#     partner_payout_cents integer NOT NULL DEFAULT 0,
#     partner_paid_at timestamp(6),
#     partner_paid_by_id bigint,
#     partner_payout_ref varchar,
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   CREATE UNIQUE INDEX IF NOT EXISTS index_vouchers_on_mimo_transaction_id ON vouchers (mimo_transaction_id);
#   CREATE UNIQUE INDEX IF NOT EXISTS index_vouchers_on_code ON vouchers (code);
#   CREATE INDEX IF NOT EXISTS index_vouchers_on_partner_id_and_status ON vouchers (partner_id, status);
#   CREATE TABLE IF NOT EXISTS partner_codes (
#     id bigserial PRIMARY KEY,
#     partner_id bigint NOT NULL,
#     mimo_item_id bigint NOT NULL,
#     code varchar NOT NULL,
#     voucher_id uuid,
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   CREATE UNIQUE INDEX IF NOT EXISTS index_partner_codes_on_mimo_item_id_and_code ON partner_codes (mimo_item_id, code);
#   CREATE INDEX IF NOT EXISTS index_partner_codes_free ON partner_codes (mimo_item_id) WHERE voucher_id IS NULL;
#   INSERT INTO schema_migrations (version) VALUES ('20261229170000') ON CONFLICT DO NOTHING;
class CreatePartnerVouchers < ActiveRecord::Migration[8.1]
  def change
    create_table :partners, if_not_exists: true do |t|
      t.string :name, null: false
      t.string :kind
      t.string :city
      t.string :contact
      t.string :status, null: false, default: "active"
      t.string :access_code_digest
      t.timestamps
    end

    add_column :mimo_items, :reward_kind, :string, null: false, default: "balance", if_not_exists: true
    add_column :mimo_items, :partner_id, :bigint, if_not_exists: true
    add_column :mimo_items, :partner_payout_cents, :integer, if_not_exists: true
    add_column :mimo_items, :voucher_valid_days, :integer, if_not_exists: true
    add_column :mimo_items, :redeem_instructions, :text, if_not_exists: true
    add_column :mimo_items, :max_quantity, :integer, if_not_exists: true
    add_column :mimo_items, :expiry_action, :string, null: false, default: "balance", if_not_exists: true
    add_column :mimo_items, :codes_source, :string, null: false, default: "geomatch", if_not_exists: true

    create_table :vouchers, id: :uuid, if_not_exists: true do |t|
      t.uuid :mimo_transaction_id, null: false
      t.bigint :mimo_item_id, null: false
      t.bigint :partner_id, null: false
      t.bigint :sender_id
      t.bigint :receiver_id
      t.string :code, null: false
      t.string :status, null: false, default: "issued"
      t.datetime :expires_at
      t.datetime :redeemed_at
      t.datetime :expiry_warned_at
      t.datetime :resolved_at
      t.string :resolution
      t.integer :partner_payout_cents, null: false, default: 0
      t.datetime :partner_paid_at
      t.bigint :partner_paid_by_id
      t.string :partner_payout_ref
      t.timestamps
    end
    add_index :vouchers, :mimo_transaction_id, unique: true, if_not_exists: true
    add_index :vouchers, :code, unique: true, if_not_exists: true
    add_index :vouchers, [ :partner_id, :status ], if_not_exists: true

    create_table :partner_codes, if_not_exists: true do |t|
      t.bigint :partner_id, null: false
      t.bigint :mimo_item_id, null: false
      t.string :code, null: false
      t.uuid :voucher_id
      t.timestamps
    end
    add_index :partner_codes, [ :mimo_item_id, :code ], unique: true, if_not_exists: true
    add_index :partner_codes, :mimo_item_id, where: "voucher_id IS NULL", name: "index_partner_codes_free", if_not_exists: true
  end
end
