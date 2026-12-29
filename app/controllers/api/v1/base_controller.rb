module Api
  module V1
    # Herda de ActionController::Base (não API) para suportar templates jbuilder.
    # Protegido via JWT — sem cookies de sessão Devise.
    class BaseController < ActionController::Base
      # Desativa CSRF (autenticação via header Authorization: Bearer)
      skip_before_action :verify_authenticity_token

      # Desativa comportamentos web que não fazem sentido na API
      skip_before_action :update_last_seen, raise: false
      skip_before_action :configure_permitted_parameters, raise: false

      before_action :authenticate_api_user!

      helper_method :current_api_user

      # Erro inesperado: a resposta não mostra detalhes internos (item 8 do documento
      # do painel); o detalhe vai só para o log.
      rescue_from StandardError do |e|
        Rails.logger.error "[API] #{e.class}: #{e.message}\n#{Array(e.backtrace).first(8).join("\n")}"
        render json: { error: 'Algo deu errado. Tente de novo em instantes.' }, status: :internal_server_error
      end

      private

      def authenticate_api_user!
        header = request.headers['Authorization']
        token  = header&.split(' ')&.last

        return api_unauthorized('Token ausente') if token.blank?

        payload            = JwtService.decode(token)
        # O código de 5 minutos da entrada da Central não é um acesso
        return api_unauthorized('Token inválido.') if payload[:scope] == 'admin_challenge'

        @jwt_payload       = payload
        @current_api_user  = User.find(payload[:sub])

        # Conta banida não usa a API (item 10 do documento do painel). O saque das
        # 48 horas é feito pelo site/app (Carteira), não por aqui.
        if @current_api_user.banned?
          @current_api_user = nil
          render json: { error: 'Conta suspensa.', banned: true }, status: :forbidden
        end

      rescue JWT::ExpiredSignature
        api_unauthorized('Token expirado. Faça login novamente.')
      rescue JWT::DecodeError
        api_unauthorized('Token inválido.')
      rescue ActiveRecord::RecordNotFound
        api_unauthorized('Usuário não encontrado.')
      end

      def current_api_user
        @current_api_user
      end

      def api_unauthorized(message)
        render json: { error: message }, status: :unauthorized
      end

      def api_not_found(message = 'Recurso não encontrado')
        render json: { error: message }, status: :not_found
      end
    end
  end
end
