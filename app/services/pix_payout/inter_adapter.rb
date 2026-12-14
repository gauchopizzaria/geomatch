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
  # (token, certificado e cache ficam no Inter::Client, compartilhado com PixChargeService)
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

    # Escopos que o inter:check testa: saque + cobrança Pix (PixChargeService)
    DIAGNOSE_SCOPES = (%w[pagamento-pix.write pagamento-pix.read extrato.read] + PixChargeService::SCOPES.split).freeze

    def name = "inter"

    def enabled?
      ActiveModel::Type::Boolean.new.cast(ENV["PIX_PAYOUT_ENABLED"]).present? && configured?
    end

    # Credenciais e certificado completos (dá para testar com bin/rails inter:check
    # antes de ligar o envio automático)
    def configured? = client.configured?
    def test_mode?  = client.test_mode?

    def send_pix(amount_cents:, pix_key:, pix_key_type:, idempotency_key:, reference:, description: nil)
      body = build_payload(amount_cents:, pix_key:, pix_key_type:, description:)

      # Mesma tentativa = mesmo UUID: se a resposta se perder e o envio se repetir,
      # o Inter reconhece o pedido em vez de pagar de novo
      response = client.post(PIX_PATH, PIX_SCOPES, body: body,
                                                   headers: { "x-id-idempotente" => self.class.idempotency_uuid(idempotency_key) })

      body_json = client.parse(response)
      code = body_json["codigoSolicitacao"].to_s.presence

      if response.success? && code
        # Aceito pelo Inter. PROCESSADO/AGENDADO/APROVACAO: nenhum prova que o dinheiro
        # chegou — quem decide é a consulta (fetch_status)
        return PixPayoutService::Result.new(status: :pending, external_id: code, raw: body_json)
      end

      if response.status >= 500
        return ambiguous("O Inter respondeu #{response.status} (#{client.error_text(body_json)})")
      end

      PixPayoutService::Result.new(
        status: :failed, external_id: code, raw: body_json,
        error: "Inter recusou o envio (#{response.status}): #{client.error_text(body_json)}"
      )
    rescue PixPayoutService::ConfigurationError => e
      # Sem token nada foi enviado: falha segura, o admin corrige a configuração e tenta de novo
      PixPayoutService::Result.new(status: :failed, error: e.message)
    rescue Faraday::Error => e
      ambiguous("Sem resposta do Inter (#{e.class})")
    end

    def fetch_status(code)
      response = client.get("#{PIX_PATH}/#{ERB::Util.url_encode(code.to_s)}", PIX_SCOPES)
      body_json = client.parse(response)

      unless response.success?
        return PixPayoutService::Result.new(status: :pending, external_id: code, raw: body_json,
                                            error: "Consulta ao Inter falhou (#{response.status}): #{client.error_text(body_json)}")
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
      key = [ "inter_balance", client.environment, client_id.to_s ]
      cached = client.cache_read(key)
      return cached unless cached.nil?

      response = client.get(BALANCE_PATH, BALANCE_SCOPES)
      body_json = client.parse(response)
      value = body_json["disponivel"] if response.success?
      cents = value.nil? ? nil : (BigDecimal(value.to_s) * 100).round.to_i
      client.cache_write(key, cents, BALANCE_CACHE_TTL) unless cents.nil?
      cents
    rescue StandardError => e
      Rails.logger.warn "[PixPayout::InterAdapter] Não consegui consultar o saldo: #{e.class}: #{e.message}"
      nil
    end

    # Diagnóstico (bin/rails inter:check): tenta um token para cada escopo e devolve
    # { "escopo" => "ok" | mensagem de erro }. Não move dinheiro.
    def diagnose_scopes(list = DIAGNOSE_SCOPES)
      client.diagnose_scopes(list)
    end

    # Resumo do certificado carregado (sem expor a chave)
    def certificate_summary = client.certificate_summary
    def credentials_summary = client.credentials_summary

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

    def client
      @client ||= Inter::Client.new(error_class: PixPayoutService::ConfigurationError, log_tag: "PixPayout::InterAdapter")
    end

    # Usado pelo inter:check para limpar o cache do saldo
    def client_id = client.client_id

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
  end
end
