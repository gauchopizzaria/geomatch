# Diário (config/recurring.yml): apaga documento e selfie da verificação enviados há
# mais tempo que o prazo (KycDocuments.retention_days). Quem ainda não tinha decisão
# volta a poder enviar de novo. dry_run: true só conta, sem apagar.
class PurgeKycDocumentsJob < ApplicationJob
  queue_as :default

  def perform(dry_run: false)
    ids = KycDocuments.expired_user_ids
    Rails.logger.info "[PurgeKycDocumentsJob] #{ids.size} conta(s) com documentos vencidos#{' (simulação)' if dry_run}"
    return ids.size if dry_run

    User.where(id: ids).find_each do |user|
      KycDocuments.purge!(user, later: false)
      # Sem decisão até o prazo: libera um novo envio (a revisão não tem mais os arquivos)
      unless user.verified?
        user.update_columns(ai_moderation_status: nil, ai_moderation_score: nil,
                            ai_moderation_details: { reason: "documents_expired" })
      end
    end
    ids.size
  end
end
