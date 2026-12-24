# frozen_string_literal: true

# Aplica os prazos de retenção da Política de Privacidade (seção 10) que já estão
# definidos (Passo 13.5 das correções LGPD). À mão: bin/rails lgpd:retention (DRY_RUN=1 só conta).
#
#   Stories ............. PurgeOldStoriesJob    (Story.retention_days, padrão 30)
#   Documento e selfie .. PurgeKycDocumentsJob  (AppConfig kyc_documents_retention_days, padrão 30)
#   Localização ......... só a última posição fica (em users). A tabela antiga `locations`
#                         (histórico; nada grava nela hoje) é esvaziada.
#
# Fora daqui de propósito, até a decisão de prazo: pagamentos, Mimos e saques
# ([CONFIRMAR] com contador), denúncias e banimentos ([DECIDIR]) e os registros de
# acesso (proposta 13.4). Esses o job só conta, para o relatório.
class RetentionPolicyJob < ApplicationJob
  queue_as :default

  def perform(dry_run: false)
    result = {
      stories: PurgeOldStoriesJob.perform_now(dry_run: dry_run),
      kyc_documents: PurgeKycDocumentsJob.perform_now(dry_run: dry_run),
      location_history: purge_location_history(dry_run)
    }
    Rails.logger.info "[RetentionPolicyJob] #{'(simulação) ' if dry_run}#{result.map { |k, v| "#{k}=#{v}" }.join(' ')}"
    result
  end

  private

  def purge_location_history(dry_run)
    count = Location.count
    return count if dry_run || count.zero?

    Location.in_batches(of: 1_000).delete_all
    count
  end
end
