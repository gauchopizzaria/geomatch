namespace :kyc do
  # Apaga documento e selfie da verificação enviados há mais que KycDocuments.retention_days
  # (AppConfig kyc_documents_retention_days, padrão 30).
  #   DRY_RUN=1 bin/rails kyc:purge   → só conta
  #   bin/rails kyc:purge             → apaga
  desc "Apaga documentos da verificação mais antigos que o prazo (DRY_RUN=1 só conta)"
  task purge: :environment do
    dry = ENV["DRY_RUN"].present?
    count = PurgeKycDocumentsJob.perform_now(dry_run: dry)
    days = KycDocuments.retention_days
    puts dry ? "Simulação: documentos de #{count} conta(s) seriam apagados (mais de #{days} dias)." : "Documentos de #{count} conta(s) apagados."
  end
end
