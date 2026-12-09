# Assinatura mensal no cartão de crédito (Mercado Pago Assinaturas / preapproval): o
# Mercado Pago cobra sozinho todo mês e avisa pelo webhook. Cada cobrança vira um
# Payment (payment_type "subscription_charge") ligado à assinatura. UUID como nas
# demais tabelas financeiras.
class CreateSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :subscriptions, id: :uuid do |t|
      t.references :user, null: false, foreign_key: true
      t.references :plan, null: false, foreign_key: true
      t.string   :status, null: false, default: "pending" # pending, authorized, paused, cancelled
      t.string   :mp_preapproval_id
      t.string   :init_point
      t.integer  :amount_cents, null: false
      t.string   :amount_currency, null: false, default: "BRL"
      t.integer  :frequency_months, null: false, default: 1
      t.datetime :authorized_at
      t.datetime :next_payment_date
      t.datetime :last_charged_at
      t.datetime :cancelled_at
      t.string   :cancelled_by # user, admin, mercado_pago, replaced
      t.string   :payment_method_id
      t.datetime :last_synced_at
      t.jsonb    :mp_payload, null: false, default: {}
      t.timestamps
    end
    add_index :subscriptions, :mp_preapproval_id, unique: true
    add_index :subscriptions, [ :user_id, :status ]

    add_reference :payments, :subscription, type: :uuid, foreign_key: true, null: true
  end
end
