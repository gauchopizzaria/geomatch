module Inter
  # Conexão com as APIs do Banco Inter (Inter Empresas / conta PJ), compartilhada por:
  #   PixPayout::InterAdapter — envio do Pix de saque (API Banking)
  #   PixChargeService        — cobrança Pix (QR Code) de depósito, Mimo e mensagem (API Pix)
  #
  # Cuida do que é igual nas duas: credenciais, certificado (mTLS), token OAuth com
  # cache e o formato de erro do Inter. Variáveis de ambiente:
  #   INTER_CLIENT_ID / INTER_CLIENT_SECRET   — da integração criada no Internet Banking PJ
  #   INTER_CERT_PATH / INTER_KEY_PATH        — caminho do .crt e do .key (Render: /etc/secrets/…)
  #   INTER_CERT_PEM  / INTER_KEY_PEM         — ou o conteúdo deles (\n escapado)
  #   INTER_ENV=sandbox                       — testes no sandbox (padrão: production)
  #   INTER_CONTA_CORRENTE                    — só se a integração tiver mais de uma conta
  #
  # Os escopos pedidos no token dependem de quem chama (cada token vale só para os
  # escopos dele): a integração precisa ter TODOS marcados — bin/rails inter:check mostra.
  class Client
    BASE_URLS = {
      "production" => "https://cdpj.partners.bancointer.com.br",
      "sandbox"    => "https://cdpj-sandbox.partners.uatinter.co"
    }.freeze

    TOKEN_PATH = "/oauth/v2/token".freeze

    # error_class: quem chama pode pedir a própria exceção (PixPayoutService::ConfigurationError)
    def initialize(error_class: Inter::ConfigurationError, log_tag: "Inter::Client")
      @error_class = error_class
      @log_tag = log_tag
    end

    # Credenciais e certificado completos
    def configured?
      client_id.present? && client_secret.present? && certificate.present? && private_key.present?
    end

    def environment
      ENV["INTER_ENV"].to_s.strip.downcase == "sandbox" ? "sandbox" : "production"
    end

    def test_mode?
      environment == "sandbox"
    end

    def client_id     = clean_credential(ENV["INTER_CLIENT_ID"])
    def client_secret = clean_credential(ENV["INTER_CLIENT_SECRET"])

    def get(path, scopes)
      authorized(scopes) { |token| connection.get(path) { |req| api_headers(req, token) } }
    end

    # body: Hash (vira JSON). headers: extras (ex.: x-id-idempotente)
    %i[post put patch].each do |verb|
      define_method(verb) do |path, scopes, body: nil, headers: {}|
        authorized(scopes) do |token|
          connection.public_send(verb, path) do |req|
            api_headers(req, token)
            headers.each { |name, value| req.headers[name] = value }
            req.body = JSON.generate(body) unless body.nil?
          end
        end
      end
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
        raise @error_class, token_error_message(response.status, body_json, scopes)
      end

      ttl = [ body_json["expires_in"].to_i.nonzero? || 3600, 120 ].max - 60
      cache_write(key, token, ttl.seconds)
      token
    end

    # Diagnóstico (bin/rails inter:check): tenta um token para cada escopo e devolve
    # { "escopo" => "ok" | mensagem de erro }. Não move dinheiro.
    def diagnose_scopes(list)
      list.index_with do |scope|
        access_token(scope, force: true)
        "ok"
      rescue @error_class, Faraday::Error => e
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

    # O cache só economiza chamadas de token (o Inter limita ~5/min). Se ele falhar
    # (ex.: tabela do Solid Cache sem o índice único), a chamada segue sem cache.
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

    private

    def base_url
      ENV["INTER_API_URL"].presence || BASE_URLS.fetch(environment)
    end

    # Colar no painel do Render costuma trazer espaço, quebra de linha ou aspas junto
    def clean_credential(value)
      value.to_s.strip.delete_prefix('"').delete_suffix('"').delete_prefix("'").delete_suffix("'").strip.presence
    end

    def log_cache_error(error)
      Rails.logger.warn "[#{@log_tag}] Cache indisponível (#{error.class}: #{error.message}) — " \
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

    def certificate
      @certificate ||= begin
        pem = read_pem("INTER_CERT_PEM", "INTER_CERT_PATH")
        OpenSSL::X509::Certificate.new(pem) if pem
      end
    rescue OpenSSL::X509::CertificateError => e
      Rails.logger.error "[#{@log_tag}] Certificado do Inter inválido: #{e.message}"
      nil
    end

    def private_key
      @private_key ||= begin
        pem = read_pem("INTER_KEY_PEM", "INTER_KEY_PATH")
        OpenSSL::PKey.read(pem) if pem
      end
    rescue OpenSSL::PKey::PKeyError => e
      Rails.logger.error "[#{@log_tag}] Chave do certificado do Inter inválida: #{e.message}"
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
