namespace :users do
  # Contas para revisão manual de idade (Passo 2 das correções LGPD): sem data de
  # nascimento, com menos de 18 anos ou com data impossível (futura ou antes de 1900).
  # Só lista IDs — não mostra nome, e-mail nem a data, e não apaga nem altera nada.
  #
  #   bin/rails users:age_review
  desc "Lista (só IDs) contas sem data de nascimento ou com menos de 18 anos, para revisão manual"
  task age_review: :environment do
    today = Date.current
    adult_limit = today - User::MINIMUM_AGE.years

    groups = {
      "Sem data de nascimento" => User.where(birthdate: nil),
      "Menos de 18 anos" => User.where(birthdate: (adult_limit + 1.day)..today),
      "Data impossível (futura ou antes de 1900)" =>
        User.where("birthdate > ? OR birthdate < ?", today, User::MIN_BIRTHDATE)
    }

    groups.each do |label, scope|
      ids = scope.order(:id).pluck(:id)
      puts "#{label}: #{ids.size}"
      puts "  IDs: #{ids.join(', ')}" if ids.any?
    end
    puts "Nada foi alterado. Revise as contas no painel do admin."
  end
end
