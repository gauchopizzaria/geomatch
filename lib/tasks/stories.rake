namespace :stories do
  # Apaga stories (e arquivos) mais antigos que Story.retention_days (STORY_RETENTION_DAYS, padrão 30).
  #   DRY_RUN=1 bin/rails stories:purge   → só conta
  #   bin/rails stories:purge             → apaga
  desc "Apaga stories e arquivos mais antigos que o prazo de guarda (DRY_RUN=1 só conta)"
  task purge: :environment do
    dry = ENV["DRY_RUN"].present?
    count = PurgeOldStoriesJob.perform_now(dry_run: dry)
    puts dry ? "Simulação: #{count} story(s) seriam apagados (mais de #{Story.retention_days} dias)." : "#{count} story(s) apagado(s)."
  end
end
