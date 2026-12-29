# Itens 14 e 15 do documento do painel do ADM 2.
#   users.coupon_plan_*: o plano que o cupom deu e até quando. Fica separado do plano
#     pago (plan_id/premium_until): quem já paga não perde os dias pagos, e no fim do
#     prazo a pessoa volta sozinha ao plano que tinha, sem cobrar nada.
#   coupons.*: tipo, parceiro, início, só conta nova, pessoa certa e lote de códigos únicos.
#   user_coupons.*: o plano e o fim de cada ativação, e se era conta nova (resultado).
#
# Produção NÃO roda migration sozinha. SQL para rodar no banco:
#
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS coupon_plan_id bigint;
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS coupon_plan_until timestamp(6);
#   ALTER TABLE coupons ADD COLUMN IF NOT EXISTS kind varchar NOT NULL DEFAULT 'event';
#   ALTER TABLE coupons ADD COLUMN IF NOT EXISTS partner varchar;
#   ALTER TABLE coupons ADD COLUMN IF NOT EXISTS starts_at timestamp(6);
#   ALTER TABLE coupons ADD COLUMN IF NOT EXISTS new_accounts_only boolean NOT NULL DEFAULT false;
#   ALTER TABLE coupons ADD COLUMN IF NOT EXISTS target_email varchar;
#   ALTER TABLE coupons ADD COLUMN IF NOT EXISTS batch_key varchar;
#   ALTER TABLE coupons ADD COLUMN IF NOT EXISTS created_by_id bigint;
#   CREATE INDEX IF NOT EXISTS index_coupons_on_batch_key ON coupons (batch_key);
#   ALTER TABLE user_coupons ADD COLUMN IF NOT EXISTS plan_code varchar;
#   ALTER TABLE user_coupons ADD COLUMN IF NOT EXISTS ends_at timestamp(6);
#   ALTER TABLE user_coupons ADD COLUMN IF NOT EXISTS new_account boolean NOT NULL DEFAULT false;
#   INSERT INTO schema_migrations (version) VALUES ('20261229150000') ON CONFLICT DO NOTHING;
class AddCouponPlanAndCouponDetails < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :coupon_plan_id, :bigint, if_not_exists: true
    add_column :users, :coupon_plan_until, :datetime, if_not_exists: true

    add_column :coupons, :kind, :string, null: false, default: "event", if_not_exists: true
    add_column :coupons, :partner, :string, if_not_exists: true
    add_column :coupons, :starts_at, :datetime, if_not_exists: true
    add_column :coupons, :new_accounts_only, :boolean, null: false, default: false, if_not_exists: true
    add_column :coupons, :target_email, :string, if_not_exists: true
    add_column :coupons, :batch_key, :string, if_not_exists: true
    add_column :coupons, :created_by_id, :bigint, if_not_exists: true
    add_index :coupons, :batch_key, if_not_exists: true

    add_column :user_coupons, :plan_code, :string, if_not_exists: true
    add_column :user_coupons, :ends_at, :datetime, if_not_exists: true
    add_column :user_coupons, :new_account, :boolean, null: false, default: false, if_not_exists: true
  end
end
