# Uma foto conferida pelo filtro (item 11 do painel do ADM 2). Ver PhotoFilter e PhotoGate.
#
#   status  pending  → na fila do Samuel (nota média, formato que a Amazon não lê, ou revisão pedida)
#           waiting  → a Amazon não respondeu; o PhotoFilterSweepJob tenta de novo
#           blocked  → barrada (pela nota alta ou pelo Samuel)
#           approved → liberada (pela nota baixa ou pelo Samuel)
#   source  upload   → foto nova: só aparece no app depois de liberada
#           rescan   → foto que já estava no app (conferida de madrugada)
#
# A foto nova em dúvida NÃO é anexada ao perfil/story: o arquivo fica guardado
# (blob_id) e é anexado só quando liberada (publish!). Assim nenhuma tela do app
# mostra foto sem conferir, sem precisar mudar cada tela.
class PhotoReview < ApplicationRecord
  STATUSES = %w[pending waiting blocked approved].freeze
  KINDS = { "avatar" => "Foto principal", "album" => "Álbum", "story" => "Story", "chat" => "Foto no chat" }.freeze
  APPEAL_DAYS = 30 # foto barrada pela IA fica guardada para revisão por até 30 dias

  belongs_to :user
  belongs_to :reviewed_by, class_name: "User", optional: true

  validates :kind, inclusion: { in: KINDS.keys }
  validates :status, inclusion: { in: STATUSES }

  scope :queue, -> { where(status: "pending").order(Arel.sql("appealed_at IS NULL, created_at")) }

  # A tabela pode ainda não existir em produção (SQL na migration 20261229130000)
  def self.available?
    @available = table_exists? if @available.nil? || @available == false
    @available
  rescue StandardError
    false
  end

  def self.reset_availability!
    @available = nil
  end

  def blob
    @blob ||= blob_id && ActiveStorage::Blob.find_by(id: blob_id)
  end

  def kind_label = KINDS[kind] || kind
  def upload?    = source == "upload"
  def appealable? = status == "blocked" && reviewed_by_id.nil? && appealed_at.nil? && blob.present? && created_at > APPEAL_DAYS.days.ago

  def record_result!(result)
    update!(score: result.score, labels: result.labels || [], scanned_at: Time.current,
            details: details.merge(result.note ? { "note" => result.note } : {}))
  end

  # Liberar (Samuel, ou a Amazon quando volta a responder): foto nova entra no app
  def approve!(admin = nil)
    transaction do
      lock!
      return self if status == "approved"

      published = upload? ? publish! : republish!
      update!(status: "approved", reviewed_by: admin, reviewed_at: Time.current,
              details: details.merge(published ? {} : { "not_published" => not_published_reason }))
    end
    PhotoReviewNoticeJob.perform_later(id) if upload? && admin
    self
  end

  # Barrar: some do app (se já estava) e a pessoa recebe o motivo. Quando o Samuel
  # barra, a decisão é final e o arquivo é apagado; quando é a IA, fica guardado para
  # a pessoa pedir revisão (PhotoReviewCleanupJob apaga depois de APPEAL_DAYS).
  def block!(admin = nil)
    transaction do
      lock!
      unpublish! # foto antiga, ou nova que já tinha sido liberada
      update!(status: "blocked", reviewed_by: admin, reviewed_at: admin ? Time.current : nil)
    end
    blob&.purge_later if admin && !attached_anywhere?
    PhotoReviewNoticeJob.perform_later(id)
    self
  end

  def appeal!
    return false unless appealable?

    update!(status: "pending", appealed_at: Time.current)
  end

  def attached_anywhere?
    blob_id.present? && ActiveStorage::Attachment.where(blob_id: blob_id).exists?
  end

  private

  # Anexa a foto liberada onde a pessoa tinha enviado. true = apareceu no app.
  def publish!
    return false unless blob && user && !user.banned?

    case kind
    when "avatar"
      previous = user.avatar.attached? ? user.avatar.blob : nil
      return true if previous&.id == blob.id

      user.avatar.detach if previous
      user.avatar.attach(blob)
      previous&.purge_later
      true
    when "album"
      return false if user.album_photos_attachments.count >= User.album_photos_limit

      user.album_photos.attach(blob)
      true
    when "story"
      story = user.stories.new(caption: details["caption"], latitude: details["latitude"] || user.latitude,
                               longitude: details["longitude"] || user.longitude)
      story.media.attach(blob)
      story.save
    else # chat: a mensagem não foi enviada; a pessoa é avisada e pode mandar de novo
      false
    end
  end

  # Foto antiga que tinha sido barrada e foi liberada na revisão: volta para onde estava
  def republish!
    return true if attached_anywhere? || details["record_type"].blank?

    record = details["record_type"].to_s.safe_constantize&.find_by(id: details["record_id"])
    return false unless blob && record && %w[avatar album_photos media].include?(details["name"])
    return false if details["name"] != "album_photos" && record.public_send(details["name"]).attached? # não troca a foto nova

    record.public_send(details["name"]).attach(blob)
    true
  end

  def not_published_reason
    case kind
    when "album" then "album_full"
    when "chat"  then "chat_resend"
    else "unavailable"
    end
  end

  # Foto antiga barrada na conferência da madrugada: sai do perfil/story (o arquivo fica)
  def unpublish!
    return unless blob_id

    ActiveStorage::Attachment.where(blob_id: blob_id, name: %w[avatar album_photos media]).find_each do |attachment|
      # delete (não destroy/purge): tira do app sem apagar o arquivo, que a revisão ainda pode liberar
      attachment.delete
      attachment.record&.touch if attachment.record.respond_to?(:touch)
    end
  end
end
