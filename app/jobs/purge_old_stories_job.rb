# Apaga stories (registro + arquivo no Active Storage/Cloudinary) publicados há mais de
# Story.retention_days (padrão 30, STORY_RETENTION_DAYS). Roda todo dia (config/recurring.yml);
# à mão: bin/rails stories:purge (DRY_RUN=1 só conta).
class PurgeOldStoriesJob < ApplicationJob
  queue_as :default

  BATCH = 200

  def perform(dry_run: false)
    scope = Story.expired_for_retention
    total = scope.count
    if dry_run
      Rails.logger.info "[PurgeOldStoriesJob] Simulação: #{total} story(s) com mais de #{Story.retention_days} dias"
      return total
    end

    removed = 0
    scope.includes(media_attachment: :blob).find_each(batch_size: BATCH) do |story|
      story.media.purge if story.media.attached?
      story.destroy!
      removed += 1
    rescue StandardError => e
      Rails.logger.error "[PurgeOldStoriesJob] Falha ao apagar Story##{story.id}: #{e.class}: #{e.message}"
    end
    Rails.logger.info "[PurgeOldStoriesJob] #{removed} de #{total} story(s) apagado(s)"
    removed
  end
end
