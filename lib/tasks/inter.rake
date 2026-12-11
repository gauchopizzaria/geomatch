# Conferência da integração com o Banco Inter (saques automáticos por Pix).
# Passo a passo completo em docs/saques-banco-inter.md.
#
#   bin/rails inter:check
#       Só leitura: mostra a configuração, pede um token e consulta o saldo.
#       Nenhum dinheiro se move.
#
#   CHAVE=52998224725 TIPO=cpf VALOR=0.10 CONFIRMAR=sim bin/rails inter:pix_teste
#       Manda UM Pix de verdade (use um valor pequeno e uma chave sua) e mostra o
#       que o Inter respondeu. Sem CONFIRMAR=sim não envia nada.
#
#   CODIGO=<codigoSolicitacao> bin/rails inter:status
#       Consulta um Pix enviado (o status que o Inter devolve; PAGO = chegou).
namespace :inter do
  def inter_adapter
    PixPayout::InterAdapter.new
  end

  desc "Confere a integração com o Banco Inter: configuração, token e saldo (não move dinheiro)"
  task check: :environment do
    adapter = inter_adapter
    present = ->(name) { ENV[name].present? ? "definido" : "(NÃO DEFINIDO)" }

    puts "\n=== CONFIGURAÇÃO ==="
    puts "PIX_PAYOUT_PROVIDER....: #{ENV['PIX_PAYOUT_PROVIDER'].presence || '(não definido → manual)'}"
    puts "PIX_PAYOUT_ENABLED.....: #{ENV['PIX_PAYOUT_ENABLED'].presence || '(não definido → desligado)'}"
    puts "INTER_ENV..............: #{adapter.test_mode? ? 'sandbox' : 'production'}"
    puts "INTER_CLIENT_ID........: #{present.('INTER_CLIENT_ID')}"
    puts "INTER_CLIENT_SECRET....: #{present.('INTER_CLIENT_SECRET')}"
    puts "Certificado (.crt).....: #{ENV['INTER_CERT_PEM'].present? ? 'INTER_CERT_PEM' : ENV['INTER_CERT_PATH'].presence || '(NÃO DEFINIDO)'}"
    puts "Chave (.key)...........: #{ENV['INTER_KEY_PEM'].present? ? 'INTER_KEY_PEM' : ENV['INTER_KEY_PATH'].presence || '(NÃO DEFINIDO)'}"
    puts "INTER_CONTA_CORRENTE...: #{ENV['INTER_CONTA_CORRENTE'].presence || '(não definido — só precisa com mais de uma conta)'}"
    puts "Credenciais completas..: #{adapter.configured? ? 'sim' : 'NÃO (falta alguma peça acima)'}"
    puts "Envio automático.......: #{adapter.enabled? ? 'LIGADO' : 'desligado'}"
    puts "Modo do painel.........: #{PixPayoutService.mode}"

    unless adapter.configured?
      puts "\nComplete as credenciais e o certificado acima e rode de novo."
      next
    end

    puts "\n=== CREDENCIAIS (sem mostrar segredo) ==="
    creds = adapter.credentials_summary
    puts "Client ID começa com....: #{creds[:client_id]}… (#{creds[:client_id_length]} caracteres)"
    puts "Client Secret...........: #{creds[:client_secret_length]} caracteres"
    cert = adapter.certificate_summary
    puts "Certificado.............: #{cert[:subject]}"
    puts "Válido até..............: #{cert[:expires_at].strftime('%d/%m/%Y')}#{' — VENCIDO' if cert[:expires_at] < Time.current}"
    puts "Certificado e chave.....: #{cert[:matches_key] ? 'combinam' : 'NÃO combinam (o .key não é deste .crt)'}"

    puts "\n=== TOKEN POR ESCOPO ==="
    results = adapter.diagnose_scopes
    results.each { |scope, outcome| puts "#{scope.ljust(22, '.')}: #{outcome == 'ok' ? 'OK' : "FALHOU — #{outcome}"}" }
    if results.values.none?("ok")
      puts "\n>> Nenhum escopo funcionou: o problema é o Client ID/Secret (ou a integração está inativa),"
      puts ">> não as permissões. Gere de novo o Secret da MESMA integração do certificado e cole sem espaços."
    elsif results.slice("pagamento-pix.write", "pagamento-pix.read").values.any? { |v| v != "ok" }
      puts "\n>> As credenciais funcionam, mas falta marcar os escopos de Pagamento Pix na integração."
    else
      puts "\nOK — o Inter libera o token para enviar e consultar Pix."
    end

    puts "\n=== SALDO (extrato.read) ==="
    Rails.cache.delete([ "inter_balance", adapter.test_mode? ? "sandbox" : "production", adapter.send(:client_id).to_s ])
    balance = adapter.balance_cents
    puts balance ? "Disponível: #{Money.new(balance, 'BRL').format}" : "Não consegui ler (marque o escopo extrato.read na integração)."
    puts
  end

  desc "Manda UM Pix de teste pelo Inter (CHAVE, TIPO, VALOR e CONFIRMAR=sim)"
  task pix_teste: :environment do
    key   = ENV["CHAVE"].to_s.strip
    type  = ENV["TIPO"].presence || "cpf"
    cents = (BigDecimal(ENV["VALOR"].presence || "0.10") * 100).round.to_i

    abort "Informe CHAVE=<sua chave Pix>." if key.empty?
    abort "TIPO deve ser um de: #{UserWallet::PIX_KEY_TYPES.join(', ')}." unless UserWallet::PIX_KEY_TYPES.include?(type)
    abort "VALOR deve ser maior que zero." unless cents.positive?
    unless ENV["CONFIRMAR"] == "sim"
      abort "Isto envia #{Money.new(cents, 'BRL').format} DE VERDADE para #{key}. Rode de novo com CONFIRMAR=sim."
    end

    adapter = inter_adapter
    abort "Credenciais do Inter incompletas — rode bin/rails inter:check." unless adapter.configured?

    result = adapter.send_pix(amount_cents: cents, pix_key: key, pix_key_type: type,
                              idempotency_key: "teste-#{SecureRandom.uuid}", reference: "teste",
                              description: "Teste GeoMatch")
    puts "Resultado: #{result.status}"
    puts "codigoSolicitacao: #{result.external_id}" if result.external_id
    puts "Erro: #{result.error}" if result.error
    puts "Resposta: #{result.raw.to_json}" if result.raw
    puts "\nConsulte com: CODIGO=#{result.external_id} bin/rails inter:status" if result.external_id
  end

  desc "Consulta um Pix enviado pelo Inter (CODIGO=<codigoSolicitacao>)"
  task status: :environment do
    code = ENV["CODIGO"].to_s.strip
    abort "Informe CODIGO=<codigoSolicitacao>." if code.empty?

    result = inter_adapter.fetch_status(code)
    status = result.raw.is_a?(Hash) ? result.raw.dig("transacaoPix", "status") : nil
    puts "Status no Inter: #{status || '(sem resposta)'} → para o GeoMatch: #{result.status}"
    puts "Erro: #{result.error}" if result.error
    puts "Resposta: #{result.raw.to_json}" if result.raw
  end
end
