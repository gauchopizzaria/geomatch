module Api
  module V1
    # Entrada da Central de administração (item 8 do documento do painel).
    #
    #   POST /api/v1/admin/session      { email, password, device_id }
    #     → { step: "otp", challenge }                  código do aplicativo autenticador
    #     → { step: "otp_setup", challenge, secret, otpauth_uri, qr_svg }   primeira vez
    #   POST /api/v1/admin/session/otp  { challenge, code, device_id }
    #     → { token, expires_in, user, backup_codes? }
    #
    # O acesso da Central vale 12 horas e só serve para /api/v1/admin (scope "admin").
    # O token do app (POST /api/v1/login, 30 dias) não abre mais a Central.
    # 5 erros seguidos (senha ou código) travam por 15 minutos (LoginThrottle).
    # Sem a tabela admin_mfa_credentials (SQL ainda não rodou) entra só com a senha.
    class AdminSessionsController < ActionController::Base
      skip_before_action :verify_authenticity_token

      ADMIN_TOKEN_TTL = 12.hours
      CHALLENGE_TTL   = 5.minutes
      WRONG_LOGIN     = "E-mail ou senha incorretos.".freeze

      rate_limit to: 30, within: 1.minute, by: -> { request.remote_ip },
                 with: -> { render json: { error: "Muitas tentativas. Espere um minuto." }, status: :too_many_requests }

      def create
        email = params[:email].to_s.downcase.strip
        return locked! if LoginThrottle.locked?(email)

        user = User.find_by(email: email)
        unless user&.valid_password?(params[:password].to_s)
          LoginThrottle.failure!(email, ip: request.remote_ip, where: "Central")
          return render json: { error: WRONG_LOGIN }, status: :unauthorized
        end
        # Mesma resposta de senha errada: não revela quem é administrador
        return render(json: { error: WRONG_LOGIN }, status: :unauthorized) unless user.admin? && !user.banned?

        LoginThrottle.reset!(email)
        return finish(user, mfa: false) unless AdminMfaCredential.available?

        credential = AdminMfaCredential.find_or_initialize_by(user: user)
        if credential.enabled?
          render json: { step: "otp", challenge: challenge_for(user, setup: false) }
        else
          credential.otp_secret = Totp.generate_secret if credential.otp_secret.blank?
          credential.save!
          uri = Totp.provisioning_uri(credential.otp_secret, account: user.email)
          render json: { step: "otp_setup", challenge: challenge_for(user, setup: true),
                         secret: credential.otp_secret, otpauth_uri: uri, qr_svg: qr_svg(uri) }
        end
      end

      def verify
        payload = JwtService.decode(params[:challenge].to_s)
        return expired! unless payload[:scope] == "admin_challenge"

        user = User.find_by(id: payload[:sub])
        return expired! unless user&.admin? && !user.banned? && AdminMfaCredential.available?
        return locked! if LoginThrottle.locked?(user.email)

        credential = AdminMfaCredential.find_by(user: user)
        return expired! unless credential&.otp_secret.present?

        setup = payload[:setup] == true && !credential.enabled?
        how = setup ? (Totp.verify(credential.otp_secret, params[:code]) && :totp) : credential.verify!(params[:code])
        unless how
          locked = LoginThrottle.failure!(user.email, ip: request.remote_ip, where: "Central (código)")
          return locked ? locked! : render(json: { error: "Código errado. Confira no aplicativo e tente de novo." }, status: :unauthorized)
        end

        LoginThrottle.reset!(user.email)
        backup_codes = nil
        if setup
          credential.update!(enabled_at: Time.current, last_used_step: Totp.step_at)
          backup_codes = credential.regenerate_backup_codes!
        end
        finish(user, mfa: true, backup_codes: backup_codes, used_backup: how == :backup, credential: credential)
      rescue JWT::ExpiredSignature, JWT::DecodeError
        expired!
      end

      private

      def finish(user, mfa:, backup_codes: nil, used_backup: false, credential: nil)
        AdminRoles.pin_owner!
        token = JwtService.encode(sub: user.id, scope: "admin", mfa: mfa, exp: ADMIN_TOKEN_TTL.from_now.to_i)
        register_device(user)
        render json: {
          token: token,
          expires_in: ADMIN_TOKEN_TTL.to_i,
          mfa: mfa,
          mfa_unavailable: !AdminMfaCredential.available?,
          backup_codes: backup_codes,
          backup_codes_left: credential&.backup_codes_left,
          used_backup_code: used_backup,
          user: Api::V1::Admin::MeController.me_json(user)
        }, status: :ok
      end

      def challenge_for(user, setup:)
        JwtService.encode(sub: user.id, scope: "admin_challenge", setup: setup, exp: CHALLENGE_TTL.from_now.to_i)
      end

      # Aparelho novo = um device_id (gerado pela Central e guardado no navegador) que
      # essa pessoa nunca usou. Guarda na Auditoria (admin_login) e avisa o dono.
      def register_device(user)
        device = params[:device_id].to_s.gsub(/[^a-zA-Z0-9-]/, "").first(64).presence ||
                 Digest::SHA256.hexdigest(request.user_agent.to_s).first(32)
        known = AdminLog.where(admin_id: user.id, action: "admin_login").where("details->>'device' = ?", device).exists?
        browser = browser_label
        ip = AdminSecurityAlert.mask_ip(request.remote_ip)
        AdminLog.create(admin_id: user.id, action: "admin_login", target_type: "User", target_id: user.id,
                        details: { device: device, aparelho: browser, ip: ip, novo: !known })
        AdminSecurityAlert.notify(:new_device, about: user, details: { aparelho: browser, ip: ip }) unless known
      rescue StandardError => e
        Rails.logger.error "[AdminSessions] registro de aparelho falhou: #{e.class}: #{e.message}"
      end

      def browser_label
        ua = request.user_agent.to_s
        os = ua[/iPhone|iPad|Android|Windows|Mac OS X|Linux/] || "Aparelho"
        os = "Mac" if os == "Mac OS X"
        nav = ua[/Edg|OPR|Chrome|Firefox|Safari/] || "navegador"
        nav = { "Edg" => "Edge", "OPR" => "Opera" }.fetch(nav, nav)
        "#{nav} no #{os}"
      end

      def qr_svg(uri)
        RQRCode::QRCode.new(uri).as_svg(module_size: 4, standalone: true, use_path: true, viewbox: true)
      rescue StandardError
        nil
      end

      def locked!
        render json: { error: LoginThrottle::LOCKED_MESSAGE, locked: true }, status: :too_many_requests
      end

      def expired!
        render json: { error: "O tempo para digitar o código acabou. Entre de novo com a senha.", restart: true }, status: :unauthorized
      end
    end
  end
end
