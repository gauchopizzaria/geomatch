module Api
  module V1
    # POST /api/v1/login
    # Não requer autenticação prévia — herda direto de ActionController::Base.
    class AuthController < ActionController::Base
      skip_before_action :verify_authenticity_token

      def login
        email = params[:email].to_s.downcase.strip
        # 5 erros seguidos travam por 15 minutos (LoginThrottle, item 8 do painel)
        if LoginThrottle.locked?(email)
          return render json: { error: LoginThrottle::LOCKED_MESSAGE, locked: true }, status: :too_many_requests
        end

        user = User.find_by(email: email)

        unless user&.valid_password?(params[:password].to_s)
          LoginThrottle.failure!(email, ip: request.remote_ip, where: "app")
          return render json: { error: 'Email ou senha incorretos.' }, status: :unauthorized
        end

        LoginThrottle.reset!(email)

        if user.banned?
          return render json: { error: 'Conta suspensa. Entre em contato com o suporte.' }, status: :forbidden
        end

        token = JwtService.encode(sub: user.id)

        response.set_header('Authorization', "Bearer #{token}")

        render json: {
          token:      token,
          expires_in: 30.days.to_i,
          user: {
            id:         user.id,
            name:       user.display_name,
            email:      user.email,
            avatar_url: user.avatar_url,
            premium:    user.premium?,
            verified:   user.verified?,
            admin:      user.admin?,
            # Conta congelada (User#freeze_account!): o login não descongela; o app
            # mostra a tela web /conta/de-volta ("Descongelar conta" ou "Agora não, sair")
            frozen:     user.account_frozen?
          }
        }, status: :ok
      end
    end
  end
end
