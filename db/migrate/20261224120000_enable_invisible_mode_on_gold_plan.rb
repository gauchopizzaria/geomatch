# Modo oculto no Gold (item 2 dos ajustes do site): a página de Planos lê a chave
# allow_invisible de plans.features e mostrava o recurso bloqueado no Gold, embora o
# app o libere (User#can_use_invisible_mode?). Só dados: liga a chave e has_incognito,
# que andam juntas (Api::V1::Admin::PlansController). Sem plano "gold", não faz nada.
class EnableInvisibleModeOnGoldPlan < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE plans
         SET features = COALESCE(features, '{}'::jsonb) || '{"allow_invisible": true}'::jsonb,
             has_incognito = true,
             updated_at = NOW()
       WHERE code = 'gold';
    SQL
  end

  def down
    # Sem volta automática: o valor anterior pode ter sido qualquer um. Para desligar:
    # UPDATE plans SET features = features || '{"allow_invisible": false}', has_incognito = false WHERE code = 'gold';
  end
end
