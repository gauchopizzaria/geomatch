# Saques por qualquer tipo de chave Pix + cobranças Pix pelo Banco Inter.
#
#   - user_wallets.payout_holder_name / payout_holder_cpf: nome completo e CPF de quem
#     recebe os saques, informados no 1º saque e travados depois (só o suporte troca).
#     O admin confere esses dados no app do Inter antes de aprovar o Pix. CPF guardado
#     criptografado (Active Record Encryption, ver config/initializers/active_record_encryption.rb).
#   - withdrawal_requests.holder_name / holder_cpf: cópia no momento do pedido.
#   - payments.provider / pix_*: depósito, mimo e mensagem pagos com Pix do Inter
#     (cobrança imediata, /pix/v2/cob). provider "mercado_pago" continua o padrão.
#
# Idempotente (column_exists?): o banco de produção já foi ajustado à mão antes.
class AddInterPixAndPayoutIdentity < ActiveRecord::Migration[8.1]
  def up
    add_column :user_wallets, :payout_holder_name, :string unless column_exists?(:user_wallets, :payout_holder_name)
    add_column :user_wallets, :payout_holder_cpf, :text unless column_exists?(:user_wallets, :payout_holder_cpf)

    add_column :withdrawal_requests, :holder_name, :string unless column_exists?(:withdrawal_requests, :holder_name)
    add_column :withdrawal_requests, :holder_cpf, :text unless column_exists?(:withdrawal_requests, :holder_cpf)

    add_column :payments, :provider, :string, null: false, default: "mercado_pago" unless column_exists?(:payments, :provider)
    add_column :payments, :pix_txid, :string unless column_exists?(:payments, :pix_txid)
    add_column :payments, :pix_copy_paste, :text unless column_exists?(:payments, :pix_copy_paste)
    add_column :payments, :pix_expires_at, :datetime unless column_exists?(:payments, :pix_expires_at)
    add_column :payments, :provider_payload, :jsonb unless column_exists?(:payments, :provider_payload)
    add_index :payments, :pix_txid, unique: true, where: "pix_txid IS NOT NULL" unless index_exists?(:payments, :pix_txid)
    add_index :payments, [ :provider, :state ] unless index_exists?(:payments, [ :provider, :state ])
  end

  def down
    remove_index :payments, [ :provider, :state ], if_exists: true
    remove_index :payments, :pix_txid, if_exists: true
    %i[provider_payload pix_expires_at pix_copy_paste pix_txid provider].each do |col|
      remove_column :payments, col if column_exists?(:payments, col)
    end
    %i[holder_cpf holder_name].each { |col| remove_column :withdrawal_requests, col if column_exists?(:withdrawal_requests, col) }
    %i[payout_holder_cpf payout_holder_name].each { |col| remove_column :user_wallets, col if column_exists?(:user_wallets, col) }
  end
end
