# Trava da entrada (item 8 do documento do painel): 5 senhas ou códigos errados
# seguidos para o mesmo e-mail fecham a entrada por 15 minutos — no site
# (Users::SessionsController), em POST /api/v1/login e na Central
# (Api::V1::AdminSessionsController). Acertar zera a conta.
#
# Fica no cache (Solid Cache em produção, no PostgreSQL): não precisa de coluna.
# Quando a conta travada é de administrador, Samuel é avisado (AdminSecurityAlert).
class LoginThrottle
  MAX_FAILURES = 5
  LOCK_TIME    = 15.minutes
  LOCKED_MESSAGE = "Muitas tentativas erradas. A entrada foi travada por 15 minutos.".freeze

  class << self
    def locked?(email)
      return false if email.blank?
      Rails.cache.read(key(email)).to_i >= MAX_FAILURES
    end

    # Conta um erro. Devolve true quando este erro travou a entrada.
    def failure!(email, ip: nil, where: "site")
      return false if email.blank?

      count = bump(key(email))
      locked = count == MAX_FAILURES
      on_lock(email, ip: ip, where: where) if locked
      locked
    end

    def reset!(email)
      Rails.cache.delete(key(email)) if email.present?
    end

    private

    def key(email)
      "login_throttle:#{Digest::SHA256.hexdigest(email.to_s.downcase.strip)}"
    end

    def bump(cache_key)
      value = Rails.cache.increment(cache_key, 1, expires_in: LOCK_TIME)
      return value if value

      # Lojas que não criam a chave no increment
      current = Rails.cache.read(cache_key).to_i + 1
      Rails.cache.write(cache_key, current, expires_in: LOCK_TIME)
      current
    end

    def on_lock(email, ip:, where:)
      user = User.find_by("LOWER(email) = ?", email.to_s.downcase.strip)
      return unless user&.admin?

      AdminLog.create(admin_id: user.id, action: "login_locked", target_type: "User", target_id: user.id,
                      details: { onde: where, tentativas: MAX_FAILURES, ip: AdminSecurityAlert.mask_ip(ip) })
      AdminSecurityAlert.notify(:login_locked, about: user, details: { onde: where, ip: AdminSecurityAlert.mask_ip(ip) })
    rescue StandardError => e
      Rails.logger.error "[LoginThrottle] aviso de trava falhou: #{e.class}: #{e.message}"
    end
  end
end
