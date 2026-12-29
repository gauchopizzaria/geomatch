# O que o app avisa sobre um anúncio (item 17 do documento do painel do ADM 2):
#   POST /anuncios/:id/visto   → apareceu na tela (a imagem/vídeo carregou)
#   POST /anuncios/:id/toque   → tocou num botão (button: site | instagram | whatsapp | share)
#   POST /anuncios/:id/mandar  → "Mandar p/ Fulano" nos Mimos: manda o anúncio na conversa
# Só contadores no anúncio: nada de quem viu ou tocou vai para a marca.
class AdsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_ad

  rate_limit to: 120, within: 1.minute, by: -> { current_user&.id || request.remote_ip }, only: %i[seen click],
             with: -> { head :too_many_requests }

  def seen
    @ad.record_impression!
    head :no_content
  end

  def click
    @ad.record_click!(params[:button])
    head :no_content
  end

  def share
    receiver = User.find_by(id: params[:receiver_id])
    match = receiver && Match.where("(user_id = :a AND matched_user_id = :b) OR (user_id = :b AND matched_user_id = :a)",
                                     a: current_user.id, b: receiver.id).first
    return render(json: { error: "Este anúncio não tem o botão de mandar." }, status: :unprocessable_entity) unless @ad.offers_share?
    return render(json: { error: "Vocês ainda não estão conectados." }, status: :unprocessable_entity) unless match
    return render(json: { error: "Este anúncio não tem link para mandar." }, status: :unprocessable_entity) unless @ad.highlight_button

    text = [ "#{@ad.title} (anúncio · #{@ad.brand})", @ad.phrase, @ad.highlight_button[:url] ].compact_blank.join("\n")
    message = match.messages.build(sender: current_user, content: text)
    if message.save
      @ad.record_click!("share")
      render json: { ok: true, message: "Enviado para #{receiver.display_name.split.first}." }
    else
      render json: { error: message.errors.full_messages.first || "Não deu para mandar agora." }, status: :unprocessable_entity
    end
  end

  private

  def set_ad
    return head(:not_found) unless Ad.available?

    @ad = Ad.not_archived.find_by(id: params[:id])
    head :not_found unless @ad
  end
end
