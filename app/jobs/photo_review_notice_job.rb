# Avisa a pessoa do destino da foto conferida pelo filtro (item 11 do painel):
# liberada depois de esperar, ou barrada (com o motivo e o caminho para pedir revisão).
class PhotoReviewNoticeJob < ApplicationJob
  queue_as :default

  def perform(review_id)
    review = PhotoReview.find_by(id: review_id)
    return unless review&.user && !review.user.banned?

    title, body = message_for(review)
    return unless title

    sender = BulkPushSender.new(title: title, body: body, url: "/fotos/analise", tag: "photo-review-#{review.id}")
    sender.deliver([ review.user ])
  rescue StandardError => e
    Rails.logger.error "[PhotoReviewNoticeJob] review=#{review_id}: #{e.class}: #{e.message}"
  ensure
    sender&.close
  end

  private

  def message_for(review)
    case review.status
    when "blocked"
      [ "Sua foto não foi publicada",
        "Ela parece ter nudez, o que não é permitido no GeoMatch. Se foi engano, toque para pedir revisão." ]
    when "approved"
      return nil unless review.upload?

      body = case review.details["not_published"]
      when "album_full"  then "Seu álbum estava cheio. Remova uma foto e envie de novo."
      when "chat_resend" then "Pode enviar de novo na conversa."
      when nil           then review.kind == "story" ? "Seu story foi publicado." : "Ela já aparece no seu perfil."
      else "Envie de novo para ela aparecer."
      end
      [ "Sua foto foi liberada", body ]
    end
  end
end
