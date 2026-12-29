# Fotos que esperam a Amazon voltar a responder (status "waiting", item 11 do painel).
# Roda a cada 10 minutos; para no primeiro erro (a Amazon continua fora).
class PhotoFilterSweepJob < ApplicationJob
  queue_as :default

  MAX_PER_RUN = 50

  def perform
    return unless PhotoFilter.enabled?

    PhotoReview.where(status: "waiting").order(:created_at).limit(MAX_PER_RUN).each do |review|
      break unless retry_review(review)
    end
  end

  private

  # false = a Amazon ainda não respondeu
  def retry_review(review)
    blob = review.blob
    return review.update!(status: "pending", details: review.details.merge("note" => "O arquivo sumiu antes de ser conferido.")) && true unless blob

    result = PhotoFilter.check_blob(blob)
    if result.unavailable?
      review.increment!(:attempts)
      return false
    end

    review.record_result!(result)
    case PhotoGate.status_for(result)
    when "approved"
      review.approve!
      PhotoReviewNoticeJob.perform_later(review.id)
    when "blocked" then review.block!
    else review.update!(status: "pending")
    end
    true
  rescue StandardError => e
    Rails.logger.error "[PhotoFilterSweepJob] review=#{review.id}: #{e.class}: #{e.message}"
    true
  end
end
