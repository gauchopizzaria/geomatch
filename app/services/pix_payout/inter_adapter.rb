module PixPayout
  # Envio do Pix de saque pela API Banking do Banco Inter (Inter Empresas / conta PJ).
  # Portal: https://developers.inter.co (seção "Pix Pagamento").
  #
  # COMO LIGAR (passo a passo completo em docs/saques-banco-inter.md):
  #   PIX_PAYOUT_PROVIDER=inter
  #   PIX_PAYOUT_ENABLED=true
  #   INTER_CLIENT_ID / INTER_CLIENT_SECRET   — da integração criada no Internet Banking PJ
  #   Certificado da integração (mTLS), de UM destes jeitos:
  #     INTER_CERT_PATH / INTER_KEY_PATH      — caminho dos arquivos .crt e .key
  #                                             (no Render: Secret Files em /etc/secrets/…)
  #     INTER_CERT_PEM  / INTER_KEY_PEM       — conteúdo dos arquivos (quebras de linha
  #                                             podem vir escapadas como \n)
  #   INTER_ENV=sandbox                       — testes no sandbox (padrão: production)
  #   INTER_CONTA_CORRENTE                    — só se a integração tiver mais de uma conta
  #                                             (só números, com dígito, sem zeros à esquerda)
  #
  # Faltando qualquer peça, enabled? é false e o saque cai no envio manual, em vez de
  # quebrar no meio (mesmo padrão do MercadoPagoAdapter).
  #
  # Como o Inter responde:
  #   POST /oauth/v2/token (client_credentials, com o certificado) → token de 1 hora.
  #     Fica em cache; o endpoint de token aceita poucas chamadas por minuto.
  #   POST /banking/v2/pix (cabeçalho x-id-idempotente = UUID) → codigoSolicitacao +
  #     tipoRetorno: PROCESSADO | AGENDADO | APROVACAO (espera alguém aprovar no
  #     Internet Banking: "Aprovar > Gestão de Aprovações"). Em nenhum caso isso já
  #     prova que o dinheiro chegou → :pending.
  #   GET /banking/v2/pix/{codigoSolicitacao} → transacaoPix.status:
  #     PAGO                                                   → :succeeded (dá baixa)
  #     FALHA, REPROVADO, EXPIRADO, CANCELADO, CANCELADO_SEM_SALDO,
  #     NAO_DEBITADO, AGENDAMENTO_CANCELADO                    → :failed (valor segue reservado)
  #     qualquer outro (CRIADO, AGUARDANDO_APROVACAO, APROVADO,
  #     AGENDADO, ENVIADO, DEBITADO…)                          → :pending
  #   CheckPendingPayoutsJob consulta os :pending a cada 10 minutos (e o botão
  #   "Atualizar status" em /admin/saques consulta na hora).
  #
  # A lista de status "pago" pode ser ajustada sem deploy por INTER_SUCCESS_STATUSES
  # (separados por vírgula; padrão PAGO) — confira no primeiro saque de teste.
  class InterAdapter
    BASE_URLS = {
      "production" => "https://cdpj.partners.bancointer.com.br",
      "sandbox"    => "https://cdpj-sandbox.partners.uatinter.co"
    }.freeze

    TOKEN_PATH   = "/oauth/v2/token".freeze
    PIX_PATH     = "/banking/v2/pix".freeze
    BALANCE_PATH = "/banking/v2/saldo".freeze

    PIX_SCOPES     = "pagamento-pix.write pagamento-pix.read".freeze
    BALANCE_SCOPES = "extrato.read".freeze

    DEFAULT_SUCCESS = %w[PAGO].freeze
    FAILED = %w[FALHA REPROVADO EXPIRADO CANCELADO CANCELADO_SEM_SALDO NAO_DEBITADO AGENDAMENTO_CANCELADO].freeze

    # Ninguém aprovou ainda no Internet Banking (integração configurada com aprovação)
    AWAITING_APPROVAL = %w[APROVACAO AGUARDANDO_APROVACAO].freeze

    # Namespace fixo: o mesmo "id do saque + tentativa" sempre vira o MESMO UUID
    IDEMPOTENCY_NAMESPACE = "6f3c3c1e-4b8e-5d7a-9a51-2f0c7c4e9b10".freeze

    # Saldo é só informativo no painel: cache curto para não gastar chamadas
    BALANCE_CACHE_TTL = 2.minutes

    MAX_DESCRIPTION = 140

    def name = "inter"

    def enabled?
      ActiveModel::Type::Boolean.new.cast(ENV["PIX_PAYOUT_ENABLED"]).present? && configured?
    end

    # Credenciais e certificado completos (dá para testar com bin/rails inter:check
    # antes de ligar o envio automático)
    def configured?
      client_id.present? && client_secret.present? && certificate.present? && private_key.present?
    end

    def test_mode?
      environment == "sandbox"
    end

    def send_pix(amount_cents:, pix_key:, pix_key_type:, idempotency_key:, reference:, description: nil)
      body = build_payload(amount_cents:, pix_key:, pix_key_type:, description:)

      response = authorized(PIX_SCOPES) do |token|
        connection.post(PIX_PATH) do |req|
          api_headers(req, token)
          # Mesma tentativa = mesmo UUID: se a resposta se perder e o envio se repetir,
          # o Inter reconhece o pedido em vez de pagar de novo
          req.headers["x-id-idempotente"] = self.class.idempotency_uuid(idempotency_key)
          req.body = JSON.generate(body)
        end
      end

      body_json = parse(response)
      code = body_json["codigoSolicitacao"].to_s.presence

      if response.success? && code
        # Aceito pelo Inter. PROCESSADO/AGENDADO/APROVACAO: nenhum prova que o dinheiro
        # chegou — quem decide é a consulta (fetch_status)
        return PixPayoutService::Result.new(status: :pending, external_id: code, raw: body_json)
      end

      if response.status >= 500
        return ambiguous("O Inter respondeu #{response.status} (#{error_text(body_json)})")
      end

      PixPayoutService::Result.new(
        status: :failed, external_id: code, raw: body_json,
        error: "Inter recusou o envio (#{response.status}): #{error_text(body_json)}"
      )
    rescue PixPayoutService::ConfigurationError => e
      # Sem token nada foi enviado: falha segura, o admin corrige a configuração e tenta de novo
      PixPayoutService::Result.new(status: :failed, error: e.message)
    rescue Faraday::Error => e
      ambiguous("Sem resposta do Inter (#{e.class})")
    end

    def fetch_status(code)
      response = authorized(PIX_SCOPES) do |token|
        connection.get("#{PIX_PATH}/#{ERB::Util.url_encode(code.to_s)}") { |req| api_headers(req, token) }
      end
      body_json = parse(response)

      unless response.success?
        return PixPayoutService::Result.new(status: :pending, external_id: code, raw: body_json,
                                            error: "Consulta ao Inter falhou (#{response.status}): #{error_text(body_json)}")
      end

      transaction = body_json["transacaoPix"].is_a?(Hash) ? body_json["transacaoPix"] : {}
      status = transaction["status"].to_s.upcase

      result_status =
        if success_statuses.include?(status) then :succeeded
        elsif FAILED.include?(status) then :failed
        else :pending
        end

      PixPayoutService::Result.new(status: result_status, external_id: code, raw: body_json,
                                   error: (failure_text(status, transaction) if result_status == :failed))
    rescue Faraday::Error => e
      PixPayoutService::Result.new(status: :pending, external_id: code, error: "Sem resposta do Inter (#{e.class})")
    end

    # Saldo disponível na conta do Inter, em centavos (nil se não deu para consultar).
    # Precisa do escopo extrato.read na integração; sem ele só não mostra o saldo.
    def balance_cents
      key = [ "inter_balance", environment, client_id.to_s ]
      cached = cache_read(key)
      return cached unless cached.nil?

      response = authorized(BALANCE_SCOPES) do |token|
        connection.get(BALANCE_PATH) { |req| api_headers(req, token) }
      end
      body_json = parse(response)
      value = body_json["disponivel"] if response.success?
      cents = value.nil? ? nil : (BigDecimal(value.to_s) * 100).round.to_i
      cache_write(key, cents, BALANCE_CACHE_TTL) unless cents.nil?
      cents
    rescue StandardError => e
      Rails.logger.warn "[PixPayout::InterAdapter] Não consegui consultar o saldo: #{e.class}: #{e.message}"
      nil
    end

    # Diagnóstico (bin/rails inter:check): tenta um token para cada escopo e devolve
    # { "escopo" => "ok" | mensagem de erro }. Não move dinheiro.
    def diagnose_scopes(list = %w[pagamento-pix.write pagamento-pix.read extrato.read])
      list.index_with do |scope|
        access_token(scope, force: true)
        "ok"
      rescue PixPayoutService::ConfigurationError, Faraday::Error => e
        e.message
      end
    end

    # Resumo do certificado carregado (sem expor a chave)
    def certificate_summary
      return nil unless certificate

      { subject: certificate.subject.to_s, expires_at: certificate.not_after,
        matches_key: private_key.present? && certificate.check_private_key(private_key) }
    end

    def credentials_summary
      { client_id: client_id.to_s.first(8), client_id_length: client_id.to_s.length,
        client_secret_length: client_secret.to_s.length }
    end

    # x-id-idempotente precisa ser um UUID
    def self.idempotency_uuid(key)
      Digest::UUID.uuid_v5(IDEMPOTENCY_NAMESPACE, key.to_s).downcase
    end

    # Formato da chave como o Pix espera: CPF/CNPJ só números, telefone com +55,
    # e-mail em minúsculas, chave aleatória como está
    def self.normalize_key(pix_key, pix_key_type)
      value = pix_key.to_s.strip
      case pix_key_type.to_s
      when "cpf", "cnpj" then value.gsub(/\D/, "")
      when "email"       then value.downcase
      when "phone"
        digits = value.gsub(/\D/, "")
        digits = "55#{digits}" unless digits.start_with?("55") && digits.size >= 12
        "+#{digits}"
      else value
      end
    end

    private

    def environment
      ENV["INTER_ENV"].to_s.strip.downcase == "sandbox" ? "sandbox" : "production"
    end

    def base_url
      ENV["INTER_API_URL"].presence || BASE_URLS.fetch(environment)
    end

    def client_id     = clean_credential(ENV["INTER_CLIENT_ID"])
    def client_secret = clean_credential(ENV["INTER_CLIENT_SECRET"])

    # Colar no painel do Render costuma trazer espaço, quebra de linha ou aspas junto
    def clean_credential(value)
      value.to_s.strip.delete_prefix('"').delete_suffix('"').delete_prefix("'").delete_suffix("'").strip.presence
    end

    def success_statuses
      custom = ENV["INTER_SUCCESS_STATUSES"].to_s.split(",").map { |s| s.strip.upcase }.compact_blank
      custom.presence || DEFAULT_SUCCESS
    end

    def build_payload(amount_cents:, pix_key:, pix_key_type:, description:)
      {
        valor: (BigDecimal(amount_cents.to_i) / 100).to_f, # número, 2 casas
        descricao: description.to_s.squish.truncate(MAX_DESCRIPTION, omission: "").presence,
        destinatario: { tipo: "CHAVE", chave: self.class.normalize_key(pix_key, pix_key_type) }
      }.compact
    end

    # Chama o bloco com um token válido. Se o Inter disser 401 (token revogado ou
    # vencido antes da hora), pega um token novo e tenta UMA vez mais.
    def authorized(scopes)
      response = yield(access_token(scopes))
      return response unless response.status == 401

      cache_delete(token_cache_key(scopes))
      yield(access_token(scopes, force: true))
    end

    def access_token(scopes, force: false)
      key = token_cache_key(scopes)
      cached = cache_read(key) unless force
      return cached if cached.present?

      response = connection.post(TOKEN_PATH) do |req|
        req.headers["Content-Type"] = "application/x-www-form-urlencoded"
        req.body = URI.encode_www_form(client_id: client_id, client_secret: client_secret,
                                       grant_type: "client_credentials", scope: scopes)
      end
      body_json = parse(response)
      token = body_json["access_token"].to_s

      if !response.success? || token.empty?
        raise PixPayoutService::ConfigurationError, token_error_message(response.status, body_json, scopes)
      end

      ttl = [ body_json["expires_in"].to_i.nonzero? || 3600, 120 ].max - 60
      cache_write(key, token, ttl.seconds)
      token
    end

    # O cache só economiza chamadas de token (o Inter limita ~5/min). Se ele falhar
    # (ex.: tabela do Solid Cache sem o índice único), o saque segue sem cache.
    def cache_read(key)
      Rails.cache.read(key)
    rescue StandardError => e
      log_cache_error(e)
      nil
    end

    def cache_write(key, value, ttl)
      Rails.cache.write(key, value, expires_in: ttl)
    rescue StandardError => e
      log_cache_error(e)
      false
    end

    def cache_delete(key)
      Rails.cache.delete(key)
    rescue StandardError => e
      log_cache_error(e)
      false
    end

    def log_cache_error(error)
      Rails.logger.warn "[PixPayout::InterAdapter] Cache indisponível (#{error.class}: #{error.message}) — " \
                        "seguindo sem cache. Para consertar: bin/rails cache:repair"
    end

    # Cabeçalhos das chamadas da API (não vão na chamada do token)
    def api_headers(req, token)
      req.headers["Authorization"] = "Bearer #{token}"
      account = ENV["INTER_CONTA_CORRENTE"].to_s.gsub(/\D/, "").sub(/\A0+/, "")
      req.headers["x-conta-corrente"] = account if account.present?
    end

    # O certificado é checado ANTES (sem ele, ou com um que o Inter não emitiu, a conexão
    # nem abre). Então 401 = certificado aceito, mas Client ID/Secret ou escopos recusados.
    def token_error_message(status, body_json, scopes)
      detail = error_text(body_json)
      detail = nil if detail.blank? || detail == "{}"
      hint =
        case status
        when 401
          "O certificado foi aceito, mas o Inter recusou o Client ID/Client Secret ou os escopos. " \
          "Confira se o ID e o Secret são da MESMA integração do certificado (copiados sem espaços), " \
          "se a integração está ativa e se os escopos #{scopes} estão marcados. Rode bin/rails inter:check para ver qual falha."
        when 400
          "Pedido recusado — confira se o certificado e a chave (.crt/.key) estão configurados e se os escopos #{scopes} existem na integração."
        else
          "Confira Client ID/Secret, o certificado e se os escopos #{scopes} estão marcados na integração."
        end
      [ "Inter não liberou o token (#{status})#{": #{detail}" if detail}.", hint ].join(" ")
    end

    def token_cache_key(scopes)
      [ "inter_token", environment, Digest::SHA256.hexdigest("#{client_id}|#{scopes}")[0, 16] ]
    end

    # Falha de rede / 5xx é ambígua: o Pix PODE ter saído. Não reenvia sozinho; o
    # admin confere no app do Inter antes de "Tentar de novo" (que gera um pedido novo).
    def ambiguous(reason)
      PixPayoutService::Result.new(
        status: :failed,
        error: "#{reason}. Confira no app do Inter (Pix > Comprovantes / Gestão de Aprovações) se o Pix saiu antes de tentar de novo."
      )
    end

    def failure_text(status, transaction)
      details = Array(transaction["erros"]).filter_map do |err|
        next unless err.is_a?(Hash)

        [ err["codigoErro"], err["descricaoErro"] ].compact_blank.join(" ")
      end
      reason = status == "CANCELADO_SEM_SALDO" ? "sem saldo na conta do Inter" : status
      ([ "Inter: #{reason}" ] + details).join(" — ")
    end

    # Erros do Inter vêm no formato "problem": title, detail e violacoes[{razao, propriedade}]
    def error_text(body_json)
      parts = [ body_json["title"], body_json["detail"] ]
      Array(body_json["violacoes"]).each do |violation|
        next unless violation.is_a?(Hash)

        parts << [ violation["propriedade"], violation["razao"] ].compact_blank.join(": ")
      end
      parts << body_json["error_description"] << body_json["message"]
      text = parts.compact_blank.join(" — ")
      (text.presence || body_json.except("raw").to_json).truncate(400)
    end

    def parse(response)
      body = response.body
      return body if body.is_a?(Hash)

      body.present? ? JSON.parse(body) : {}
    rescue JSON::ParserError
      { "raw" => body.to_s.truncate(500) }
    end

    def certificate
      @certificate ||= begin
        pem = read_pem("INTER_CERT_PEM", "INTER_CERT_PATH")
        OpenSSL::X509::Certificate.new(pem) if pem
      end
    rescue OpenSSL::X509::CertificateError => e
      Rails.logger.error "[PixPayout::InterAdapter] Certificado do Inter inválido: #{e.message}"
      nil
    end

    def private_key
      @private_key ||= begin
        pem = read_pem("INTER_KEY_PEM", "INTER_KEY_PATH")
        OpenSSL::PKey.read(pem) if pem
      end
    rescue OpenSSL::PKey::PKeyError => e
      Rails.logger.error "[PixPayout::InterAdapter] Chave do certificado do Inter inválida: #{e.message}"
      nil
    end

    # Conteúdo direto (com \n escapado, como a APNS_KEY_P8) ou caminho do arquivo
    def read_pem(content_var, path_var)
      content = ENV[content_var].to_s.gsub("\\n", "\n").strip
      return content if content.present?

      path = ENV[path_var].to_s.strip
      return nil if path.empty? || !File.file?(path)

      File.read(path).strip.presence
    end

    def connection
      @connection ||= Faraday.new(
        url: base_url,
        ssl: { client_cert: certificate, client_key: private_key, verify: true }
      ) do |f|
        f.headers["Content-Type"] = "application/json"
        f.headers["Accept"]       = "application/json"
        f.options.open_timeout = 5
        f.options.timeout      = 20
        f.adapter Faraday.default_adapter
      end
    end
  end
end
