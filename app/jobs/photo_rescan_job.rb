# Confere, aos poucos e de madrugada, as fotos que já estavam no app antes do filtro
# (item 11 do painel): foto principal, álbum e stories no ar. Nota média vai para a
# fila do Samuel (continua no ar até ele decidir); nota alta sai do app na hora.
# Também apaga o arquivo das fotos barradas pela IA que ninguém pediu para revisar
# em PhotoReview::APPEAL_DAYS dias.
class PhotoRescanJob < ApplicationJob
  queue_as :default

  DEFAULT_AVATAR = "avatarfoto.jpg".freeze

  def perform(limit = nil)
    return unless PhotoReview.available?

    purge_expired_blocked
    return unless PhotoFilter.enabled?

    PhotoFilterSweepJob.perform_now
    limit ||= AppConfig.app(:photo_filter_rescan_batch).to_i
    candidates(limit).each { |attachment| break unless rescan(attachment) }
  end

  private

  def candidates(limit)
    reviewed = PhotoReview.where.not(blob_id: nil).select(:blob_id)
    live_stories = Story.where(created_at: AppConfig.app(:stories_hours).to_i.hours.ago..).select(:id)
    ActiveStorage::Attachment.joins(:blob)
      .where(active_storage_blobs: { content_type: %w[image/jpeg image/png image/webp image/heic image/heif] })
      .where.not(active_storage_blobs: { filename: DEFAULT_AVATAR })
      .where.not(blob_id: reviewed)
      .where("(active_storage_attachments.record_type = 'User' AND active_storage_attachments.name IN ('avatar', 'album_photos')) OR " \
             "(active_storage_attachments.record_type = 'Story' AND active_storage_attachments.name = 'media' AND active_storage_attachments.record_id IN (#{live_stories.to_sql}))")
      .order(:id).limit(limit.clamp(0, 2000)).includes(:blob)
  end

  # false = a Amazon não respondeu; tenta de novo na próxima madrugada
  def rescan(attachment)
    user = attachment.record_type == "User" ? User.find_by(id: attachment.record_id) : Story.find_by(id: attachment.record_id)&.user
    return true unless user

    result = PhotoFilter.check_blob(attachment.blob)
    return false if result.unavailable?

    kind = { "avatar" => "avatar", "album_photos" => "album", "media" => "story" }.fetch(attachment.name)
    review = PhotoReview.create!(
      user: user, kind: kind, source: "rescan", blob_id: attachment.blob_id, status: "pending",
      score: result.score, labels: result.labels || [], scanned_at: Time.current,
      details: { "record_type" => attachment.record_type, "record_id" => attachment.record_id, "name" => attachment.name,
                 "already_live" => true }.merge(result.note ? { "note" => result.note } : {})
    )
    case PhotoGate.status_for(result)
    when "approved" then review.update!(status: "approved")
    when "blocked"  then review.block!
    end
    true
  rescue StandardError => e
    Rails.logger.error "[PhotoRescanJob] attachment=#{attachment.id}: #{e.class}: #{e.message}"
    true
  end

  def purge_expired_blocked
    PhotoReview.where(status: "blocked", reviewed_by_id: nil).where(created_at: ...PhotoReview::APPEAL_DAYS.days.ago)
               .where.not(blob_id: nil).find_each do |review|
      review.blob&.purge_later unless review.attached_anywhere?
      review.update_columns(blob_id: nil, updated_at: Time.current)
    end
  end
end
