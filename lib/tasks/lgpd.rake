namespace :lgpd do
  # Prazos de retenção da Política de Privacidade (RetentionPolicyJob).
  #   DRY_RUN=1 bin/rails lgpd:retention   → só conta
  #   bin/rails lgpd:retention             → apaga
  desc "Aplica os prazos de retenção da Política (DRY_RUN=1 só conta)"
  task retention: :environment do
    dry = ENV["DRY_RUN"].present?
    result = RetentionPolicyJob.perform_now(dry_run: dry)
    verb = dry ? "seriam apagados" : "apagados"

    puts "Stories (mais de #{Story.retention_days} dias): #{result[:stories]} #{verb}"
    puts "Documentos da verificação (mais de #{KycDocuments.retention_days} dias): #{result[:kyc_documents]} conta(s), #{verb}"
    puts "Histórico antigo de localização (tabela locations): #{result[:location_history]} registro(s) #{verb}"
    puts "Sem prazo definido ainda (nada apagado): pagamentos, Mimos, saques, denúncias e registros de acesso."
  end
end
