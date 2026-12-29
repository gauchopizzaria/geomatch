# Item 8 e 9 do documento do painel: código no celular (TOTP) para entrar na Central
# e papel de cada pessoa da equipe (dono, financeiro, atendimento, conteúdo do site).
#
# Em produção as migrations não rodam sozinhas. SQL equivalente:
#
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS admin_role varchar;
#   CREATE TABLE IF NOT EXISTS admin_mfa_credentials (
#     id bigserial PRIMARY KEY,
#     user_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
#     otp_secret text,
#     enabled_at timestamp(6),
#     last_used_step bigint,
#     backup_code_digests jsonb NOT NULL DEFAULT '[]',
#     created_at timestamp(6) NOT NULL,
#     updated_at timestamp(6) NOT NULL
#   );
#   CREATE UNIQUE INDEX IF NOT EXISTS index_admin_mfa_credentials_on_user_id ON admin_mfa_credentials (user_id);
#   INSERT INTO schema_migrations (version) VALUES ('20261229120000') ON CONFLICT DO NOTHING;
#
# Enquanto o SQL não rodar, a Central entra só com a senha (acesso de 12 horas) e
# avisa no topo que o código no celular está desligado.
class CreateAdminMfaCredentials < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :admin_role, :string, if_not_exists: true

    create_table :admin_mfa_credentials, if_not_exists: true do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.text :otp_secret
      t.datetime :enabled_at
      t.bigint :last_used_step
      t.jsonb :backup_code_digests, null: false, default: []
      t.timestamps
    end
  end
end
