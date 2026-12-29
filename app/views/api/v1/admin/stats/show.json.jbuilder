json.generated_at Time.current.iso8601

json.users do
  json.total        @stats[:total_users]
  json.active_now   @stats[:active_now]
  json.new_today    @stats[:new_today]
  json.banned       @stats[:banned_users]
  json.dau          @stats[:dau]
  json.mau          @stats[:mau]
  json.verified     @stats[:verified]
end

json.engagement do
  json.total_matches            @stats[:total_matches]
  json.messages_today           @stats[:messages_today]
  json.matches_7d               @stats[:matches_7d]
  json.real_connections_7d      @stats[:real_connections_7d]
  json.real_connections_prev_7d @stats[:real_connections_prev_7d]
end

json.moderation do
  json.pending_reports  @stats[:pending_reports]
  json.pending_kyc      @stats[:pending_kyc]
  json.reported_stories @stats[:reported_stories]
  json.pending_photos   @stats[:pending_photos]
end

# Papéis da equipe (item 9): dinheiro só para quem abre Receita/Carteira
if @show_money
  json.wallet do
    json.pending_payouts @stats[:pending_payouts]
  end

  json.revenue do
    json.subscriptions_count @stats[:subscriptions_count]
    json.mrr_cents           @stats[:mrr_cents]
    json.mrr_brl             (@stats[:mrr_cents] / 100.0).round(2)
  end
end
