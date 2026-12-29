# Porta de entrada das fotos novas no filtro (item 11 do painel). Cada tela de envio
# chama admit antes de anexar:
#
#   admission = PhotoGate.admit(user: current_user, kind: "album", file: params[:foto])
#   if admission.pass?
#     current_user.album_photos.attach(admission.attachable)
#   else
#     flash[:alert] = admission.message   # em análise ou barrada
#   end
#
# Com o filtro desligado (o padrão), admit devolve pass com o próprio arquivo: o app
# se comporta exatamente como antes.
module PhotoGate
  Admission = Struct.new(:status, :attachable, :review, :message, keyword_init: true) do
    def pass? = status == :pass
  end

  HELD_MESSAGE = "Sua foto está em análise e aparece assim que for liberada.".freeze
  CHAT_HELD_MESSAGE = "Essa foto precisa ser conferida antes de ir para o chat. Você recebe um aviso quando ela for liberada.".freeze
  BLOCKED_MESSAGE = "Essa foto não foi publicada: ela parece ter nudez, o que não é permitido no GeoMatch. " \
                    "Se achar que foi engano, peça revisão em Perfil › Fotos em análise.".freeze

  module_function

  def enabled?
    PhotoFilter.enabled?
  end

  # file: ActionDispatch::Http::UploadedFile ou ActiveStorage::Blob já enviado.
  # blob: o mesmo arquivo já enviado (o chat sobe antes), para não subir duas vezes.
  def admit(user:, kind:, file:, blob: nil, details: {})
    file = ActiveStorage::Blob.find_signed(file) || file if file.is_a?(String) && enabled? # signed_id (envio direto)
    return Admission.new(status: :pass, attachable: blob || file) unless enabled? && user && screenable?(file)

    blob ||= file.is_a?(ActiveStorage::Blob) ? file : upload_blob(file)
    result = file.is_a?(ActiveStorage::Blob) ? PhotoFilter.check_blob(blob) : PhotoFilter.check_upload(file)
    status = status_for(result)
    review = PhotoReview.create!(user: user, kind: kind, source: "upload", blob_id: blob.id, status: status,
                                 score: result.score, labels: result.labels || [], scanned_at: (Time.current unless result.unavailable?),
                                 details: details.stringify_keys.merge(result.note ? { "note" => result.note } : {}))
    return Admission.new(status: :pass, attachable: blob, review: review) if status == "approved"

    PhotoReviewNoticeJob.perform_later(review.id) if status == "blocked"
    message = status == "blocked" ? BLOCKED_MESSAGE : (kind == "chat" ? CHAT_HELD_MESSAGE : HELD_MESSAGE)
    Admission.new(status: status.to_sym, attachable: nil, review: review, message: message)
  rescue StandardError => e
    # Falha nossa (não da Amazon): nunca deixa a foto passar sem conferir
    Rails.logger.error "[PhotoGate] user=#{user&.id} kind=#{kind}: #{e.class}: #{e.message}"
    Admission.new(status: :error, attachable: nil, message: "Não deu para enviar a foto agora. Tente de novo em instantes.")
  end

  def status_for(result)
    if result.unavailable? then "waiting"
    elsif result.block? then "blocked"
    elsif result.review? then "pending"
    else "approved"
    end
  end

  def screenable?(file)
    type = file.respond_to?(:content_type) ? file.content_type.to_s : ""
    type.start_with?("image/", "video/")
  end

  def upload_blob(file)
    file.tempfile.rewind if file.respond_to?(:tempfile)
    ActiveStorage::Blob.create_and_upload!(
      io: file.respond_to?(:tempfile) ? file.tempfile : file, filename: file.original_filename.presence || "foto",
      content_type: file.content_type
    )
  end
end
