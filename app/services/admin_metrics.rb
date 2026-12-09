# Contas que a Central de administração usa em mais de uma tela (estatísticas, receita,
# cidades, mercado). Só agregados — nenhum conteúdo de conversa.
module AdminMetrics
  module_function

  # Conexão real: match com 5+ mensagens de cada lado (a métrica principal da Central).
  # Conta os matches criados no período que chegaram lá.
  def real_connections(range)
    match_ids = Match.where(created_at: range).pluck(:id)
    return 0 if match_ids.empty?

    per_match = Hash.new { |hash, key| hash[key] = [] }
    Message.where(match_id: match_ids).group(:match_id, :sender_id).count.each do |(match_id, _sender), count|
      per_match[match_id] << count
    end
    per_match.count { |_id, counts| counts.size >= 2 && counts.min >= 5 }
  end

  def pending_kyc_scope
    User.where(verified: false, banned_at: nil).joins(:document_front_attachment)
  end

  def free_plan
    Plan.find_by(code: "free") || Plan.find_by(name: "Free")
  end

  # Quem está com plano pago válido agora
  def paying_users
    free = free_plan
    scope = User.where.not(plan_id: nil).where(banned_at: nil)
    scope = scope.where.not(plan_id: free.id) if free
    scope.where("premium_until IS NULL OR premium_until > ?", Time.current)
  end

  # MRR: preço mensal do plano de cada assinante pago (cortesias do admin ficam de fora)
  def mrr_cents(at = Time.current)
    free = free_plan
    scope = User.joins(:plan).where.not(plan_id: nil).where("premium_until > ?", at).where("premium_until < ?", at + 50.years)
    scope = scope.where.not(plan_id: free.id) if free
    scope.sum("plans.price_cents / GREATEST(plans.duration_months, 1)").to_i
  end

  # Receita de planos (avulso + assinatura) aprovada no período, em centavos
  def plan_revenue_cents(range)
    Payment.approved.where(paid_at: range, payment_type: %w[plan_purchase subscription_charge])
           .joins(:plan).sum("plans.price_cents").to_i
  end

  # Mensagens avulsas compradas no período (valor real pago está no payload do MP)
  def avulso_revenue_cents(range)
    Payment.approved.where(paid_at: range, payment_type: "one_off_message").sum do |payment|
      amount = payment.mercado_pago_payload.is_a?(Hash) ? payment.mercado_pago_payload["transaction_amount"] : nil
      amount ? (amount.to_f * 100).round : Setting.one_off_message_price
    end
  end

  # Taxa da plataforma nos mimos concluídos no período
  def mimo_fees_cents(range)
    MimoTransaction.completed.where(created_at: range).sum(:platform_fee_cents).to_i
  end
end
