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
#
#   bin/rails inter:webhook            (ou URL=https://… bin/rails inter:webhook)
#       Registra no Inter a URL que avisa quando um Pix de cobrança é pago
#       (depósito, Mimo, mensagem — PixChargeService). Padrão: APP_BASE_URL/webhooks/inter.
#       MOSTRAR=sim só mostra o que está registrado.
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
    puts "\n--- Cobrança Pix (depósito, Mimo, mensagem) ---"
    puts "PIX_CHARGE_PROVIDER....: #{ENV['PIX_CHARGE_PROVIDER'].presence || '(não definido → só Mercado Pago)'}"
    puts "INTER_PIX_KEY..........: #{PixChargeService.pix_key.presence || '(NÃO DEFINIDO — chave Pix da conta PJ no Inter)'}"
    puts "Cobrança Pix pelo Inter: #{PixChargeService.enabled? ? 'LIGADA' : 'desligada'}"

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
    if results.slice(*PixChargeService::SCOPES.split).values.any? { |v| v != "ok" }
      puts ">> Para receber por Pix (QR Code) marque também os escopos cob.write e cob.read"
      puts ">> (\"Pix\" na integração) — sem eles tudo continua só no Mercado Pago."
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

  # Pergunta ao Inter, escopo por escopo, o que a integração libera. Serve para
  # descobrir se a integração foi criada com as permissões de RECEBER Pix (API Pix /
  # Pix Automático) em vez das de ENVIAR Pix (Banking → Pagamento Pix).
  # O Inter limita o endpoint de token (~5 chamadas/min), por isso a pausa.
  INTER_SCOPE_GROUPS = {
    "Enviar Pix (é o que o saque usa)" => %w[pagamento-pix.write pagamento-pix.read],
    "Extrato e saldo" => %w[extrato.read],
    "Receber Pix: cobranças / QR Code (API Pix)" => %w[cob.write cob.read cobv.write pix.read webhook.write],
    "Pix Automático (cobrança recorrente)" => %w[rec.write cobr.write],
    "Boletos" => %w[boleto-cobranca.write pagamento-boleto.write],
    "Pagamento em lote" => %w[pagamento-lote.write]
  }.freeze

  desc "Lista quais escopos a integração do Inter libera (demora ~3 min; não move dinheiro)"
  task escopos: :environment do
    adapter = inter_adapter
    abort "Credenciais do Inter incompletas — rode bin/rails inter:check." unless adapter.configured?

    pause = ENV.fetch("PAUSA", "13").to_i
    total = INTER_SCOPE_GROUPS.values.flatten.size
    puts "Testando #{total} escopos, um a cada #{pause}s (limite do Inter)…"
    granted = []

    INTER_SCOPE_GROUPS.each do |group, scopes|
      puts "\n#{group}"
      scopes.each do |scope|
        result = adapter.diagnose_scopes([ scope ])[scope]
        if result.include?("(429)")
          puts "  #{scope.ljust(24, '.')}: limite do Inter, esperando 60s…"
          sleep 60
          result = adapter.diagnose_scopes([ scope ])[scope]
        end
        ok = result == "ok"
        granted << scope if ok
        puts "  #{scope.ljust(24, '.')}: #{ok ? 'LIBERADO' : "não (#{result[/\((\d{3})\)/, 1] || result.first(60)})"}"
        sleep pause
      end
    end

    puts "\n=== CONCLUSÃO ==="
    if (%w[pagamento-pix.write pagamento-pix.read] - granted).empty?
      puts "A integração libera o envio de Pix. Clique em \"Tentar de novo\" no saque."
    else
      puts "Escopos liberados: #{granted.join(', ').presence || 'nenhum'}"
      puts "Falta a permissão de ENVIAR Pix (Banking → Pagamento Pix). Ela é diferente das de receber"
      puts "Pix (cobrança, QR Code, Pix Automático). Crie/edite a integração marcando \"Pagamento Pix\"."
    end
  end

  desc "Registra no Inter o webhook da cobrança Pix (URL=… opcional; MOSTRAR=sim só consulta)"
  task webhook: :environment do
    abort "Defina INTER_PIX_KEY (a chave Pix da conta PJ no Inter que recebe)." if PixChargeService.pix_key.blank?
    abort "Credenciais do Inter incompletas — rode bin/rails inter:check." unless inter_adapter.configured?

    if ENV["MOSTRAR"] == "sim"
      puts PixChargeService.webhook_info.inspect
      next
    end

    base = ENV["APP_BASE_URL"].to_s.delete_suffix("/")
    url = ENV["URL"].presence || (base.present? ? "#{base}/webhooks/inter" : nil)
    abort "Informe URL=https://seu-dominio/webhooks/inter (ou defina APP_BASE_URL)." if url.blank?
    abort "O Inter só aceita URL https." unless url.start_with?("https://")

    PixChargeService.register_webhook!(url)
    puts "OK — o Inter vai avisar em #{url}/pix quando uma cobrança for paga."
    puts "(Mesmo sem o aviso, ReconcilePixChargesJob confere as cobranças a cada 5 minutos.)"
  rescue PixChargeService::Error, Inter::ConfigurationError => e
    abort e.message
  end
end
