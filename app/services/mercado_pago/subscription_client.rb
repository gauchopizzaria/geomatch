module MercadoPago
  # Chamadas à API de Assinaturas do Mercado Pago (preapproval) e às cobranças que ela
  # gera (authorized_payments — o SDK não tem esse recurso; usamos a mesma base HTTP dele).
  # Mesma conta e mesmo token do Checkout Pro (MERCADO_PAGO_ACCESS_TOKEN).
  #
  # Referência: https://www.mercadopago.com.br/developers/pt/reference/subscriptions/_preapproval/post
  class SubscriptionClient
    require "mercadopago"

    class ConfigurationError < StandardError; end

    class ProviderError < StandardError
      attr_reader :status

      def initialize(message, status: nil)
        super(message)
        @status = status
      end
    end

    # Cobranças de uma assinatura (o SDK 2.x só tem /preapproval)
    class AuthorizedPayments < ::Mercadopago::MPBase
      def get(id)
        _get(uri: "/authorized_payments/#{id}")
      end

      def search(filters)
        _get(uri: "/authorized_payments/search", filters: filters)
      end
    end

    def initialize(access_token: ENV["MERCADO_PAGO_ACCESS_TOKEN"])
      raise ConfigurationError, "MERCADO_PAGO_ACCESS_TOKEN não configurado" if access_token.blank?

      @sdk = ::Mercadopago::SDK.new(access_token)
      @authorized_payments = AuthorizedPayments.new(
        ::Mercadopago::RequestOptions.new(access_token: access_token), ::Mercadopago::HttpClient.new
      )
    end

    def create_preapproval(body)
      request("criar a assinatura") { sdk.preapproval.create(body) }
    end

    def preapproval(id)
      request("consultar a assinatura #{id}") { sdk.preapproval.get(id) }
    end

    def update_preapproval(id, body)
      request("alterar a assinatura #{id}") { sdk.preapproval.update(id, body) }
    end

    def authorized_payment(id)
      request("consultar a cobrança #{id}") { authorized_payments.get(id) }
    end

    # Cobranças de uma assinatura, mais recentes primeiro
    def authorized_payments_for(preapproval_id, limit: 50)
      body = request("listar as cobranças da assinatura #{preapproval_id}") do
        authorized_payments.search(preapproval_id: preapproval_id, limit: limit, offset: 0)
      end
      Array(body["results"])
    end

    private

    attr_reader :sdk, :authorized_payments

    # O SDK não levanta erro quando o Mercado Pago recusa: devolve { status:, response: }.
    # Em timeout/queda de rede ele mesmo quebra (NoMethodError em e.response.body), por
    # isso o bloco inteiro fica dentro do rescue.
    def request(what)
      result = yield
      status = (result[:status] || result["status"]).to_i
      body   = result[:response] || result["response"] || {}
      return body if status.between?(200, 299)

      detail = body.is_a?(Hash) ? (body["message"] || body["error"] || body.to_s) : body.to_s
      raise ProviderError.new("Mercado Pago recusou #{what} (HTTP #{status}): #{detail}", status: status)
    rescue ProviderError
      raise
    rescue StandardError => e
      raise ProviderError, "Sem resposta do Mercado Pago ao #{what}: #{e.class}: #{e.message}"
    end
  end
end
