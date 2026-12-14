# Chaves do Active Record Encryption (usado no CPF de quem recebe saques:
# UserWallet#payout_holder_cpf e WithdrawalRequest#holder_cpf).
#
# Ordem de preferência:
#   1. ENV ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY / _DETERMINISTIC_KEY / _KEY_DERIVATION_SALT
#   2. credentials (active_record_encryption.*), se existirem
#   3. derivadas do secret_key_base — funciona sem configurar nada no Render.
#
# Atenção: com a opção 3, trocar o SECRET_KEY_BASE torna os CPFs já guardados ilegíveis.
# Para desacoplar, gere chaves com `bin/rails db:encryption:init` e coloque nas ENV acima.
Rails.application.configure do
  creds     = Rails.application.credentials.active_record_encryption || {}
  generator = Rails.application.key_generator
  derive    = ->(name) { generator.generate_key("geomatch/active_record_encryption/#{name}", 32).unpack1("H*") }

  config.active_record.encryption.primary_key =
    ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"].presence || creds[:primary_key].presence || derive.call("primary_key")
  config.active_record.encryption.deterministic_key =
    ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"].presence || creds[:deterministic_key].presence || derive.call("deterministic_key")
  config.active_record.encryption.key_derivation_salt =
    ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"].presence || creds[:key_derivation_salt].presence || derive.call("key_derivation_salt")
end
