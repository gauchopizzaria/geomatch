json.generated_at Time.current.iso8601

json.database do
  json.status     @db_latency ? 'ok' : 'error'
  json.latency_ms @db_latency
  json.pool do
    json.size    @pool_stat[:size]
    json.busy    @pool_stat[:busy]
    json.idle    @pool_stat[:idle]
    json.waiting @pool_stat[:waiting]
  end
  json.cache_adapter @cache_stat[:adapter]
end

json.revenue do
  json.total_brl       @revenue[:total_brl]
  json.mrr_brl         @revenue[:mrr_brl]
  json.paid_payments   @revenue[:paid_payments]
  json.premium_users   @revenue[:premium_users]
  json.free_users      @revenue[:free_users]
  json.total_users     @revenue[:total_users]
  json.conversion_rate @revenue[:conversion_rate]
end

# Fila do Solid Queue (tarefas em segundo plano). Disponibilidade, p95 e erros dependem
# de um monitor externo (Render/Sentry) e ficam vazios aqui.
json.jobs do
  begin
    oldest = SolidQueue::ReadyExecution.minimum(:created_at)
    json.queued     SolidQueue::ReadyExecution.count
    json.failed_24h SolidQueue::FailedExecution.where(created_at: 24.hours.ago..).count
    json.latency_s  oldest ? (Time.current - oldest).round(1) : 0
  rescue StandardError
    json.queued nil
    json.failed_24h nil
    json.latency_s nil
  end
end

json.app do
  json.uptime_pct nil
  json.p95_ms     nil
  json.errors_24h nil
  json.version    ENV['RENDER_GIT_COMMIT'].to_s.first(7).presence
end
