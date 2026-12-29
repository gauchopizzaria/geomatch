# Avisa quem paga um plano que um limite vai piorar na próxima renovação (item 14 do
# painel: "se um limite piorar para quem já paga, avisar antes e só aplicar na renovação").
class PlanChangeNoticeJob < ApplicationJob
  queue_as :default

  LABELS = {
    "likes_limit" => "o limite de ois",
    "messages_limit" => "o limite de mensagens",
    "allows_invisible?" => "o modo oculto"
  }.freeze

  def perform(plan_id, rules)
    plan = Plan.find_by(id: plan_id)
    return unless plan

    what = Array(rules).filter_map { |r| LABELS[r.to_s] }.to_sentence(last_word_connector: " e ")
    body = "Na sua próxima renovação muda #{what}. Até lá, tudo continua como está. Toque para ver."
    sender = BulkPushSender.new(title: "Mudança no GeoMatch #{plan.name}", body: body, url: "/plans", tag: "plan-change-#{plan.id}")
    plan.users.where("premium_until > ?", Time.current).where(banned_at: nil).find_in_batches(batch_size: 500) do |batch|
      sender.deliver(batch)
    end
  rescue StandardError => e
    Rails.logger.error "[PlanChangeNoticeJob] plan=#{plan_id}: #{e.class}: #{e.message}"
  ensure
    sender&.close
  end
end
