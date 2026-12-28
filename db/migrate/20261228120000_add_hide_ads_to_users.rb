# "Não ver anúncios" (Gold) — interruptor do cartão "Seu plano" em Meu Perfil.
#
# Sem padrão de propósito: vazio (NULL) = ligado. Assim todo Gold já começa sem anúncios
# e só quem desligar fica com false. Idempotente; em produção a coluna é criada à mão:
#   ALTER TABLE users ADD COLUMN IF NOT EXISTS hide_ads boolean;
# Enquanto ela não existe, o Gold continua sem anúncios (User#ads_hidden?) e o
# interruptor responde 503 ao tentar mudar.
class AddHideAdsToUsers < ActiveRecord::Migration[8.1]
  def up
    return if column_exists?(:users, :hide_ads)

    add_column :users, :hide_ads, :boolean
  end

  def down
    remove_column :users, :hide_ads if column_exists?(:users, :hide_ads)
  end
end
