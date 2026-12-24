# Documento (frente e verso) e selfie da verificação de identidade (LGPD).
#
# - Apagados logo após a decisão: aprovação automática (AnalyzeVerificationPhotoJob),
#   aprovação manual ou recusa (Api::V1::Admin::ModerationController).
# - Rede de segurança: PurgeKycDocumentsJob (diário) e `bin/rails kyc:purge` apagam o
#   que passou do prazo (AppConfig kyc_documents_retention_days, padrão 30) desde o envio,
#   mesmo sem decisão — é a promessa feita na tela de verificação.
module KycDocuments
  ATTACHMENTS = %i[document_front document_back selfie_with_document].freeze

  module_function

  def retention_days
    days = AppConfig.app(:kyc_documents_retention_days).to_i
    days.between?(1, 30) ? days : 30
  end

  def attached?(user)
    ATTACHMENTS.any? { |name| user.public_send(name).attached? }
  end

  def complete?(user)
    ATTACHMENTS.all? { |name| user.public_send(name).attached? }
  end

  # Apaga os três arquivos (no Cloudinary/Active Storage também)
  def purge!(user, later: true)
    ATTACHMENTS.each do |name|
      attachment = user.public_send(name)
      next unless attachment.attached?

      later ? attachment.purge_later : attachment.purge
    end
  end

  # IDs de contas com algum documento enviado há mais tempo que o prazo
  def expired_user_ids(now: Time.current)
    ActiveStorage::Attachment.where(record_type: "User", name: ATTACHMENTS.map(&:to_s))
                             .where("created_at < ?", now - retention_days.days)
                             .distinct.pluck(:record_id)
  end
end
