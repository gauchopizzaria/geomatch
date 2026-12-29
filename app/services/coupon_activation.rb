# Ativa um cupom para uma pessoa (item 15 do painel do ADM 2).
#
#   CouponActivation.call(user, "FESTA7")  # => { success:, message: }
#
# - Dá o plano do cupom (Plus ou Gold) inteiro: User#coupon_plan_id/_until, que todas as
#   permissões leem (User#effective_plan). Não mexe no plano pago nem em premium_until.
# - No fim do prazo a pessoa volta sozinha ao plano que tinha.
# - Trava a linha do cupom: duas pessoas não pegam a última vaga juntas.
# - Tentativas de código por pessoa são limitadas (MAX_ATTEMPTS por hora).
# Sem as colunas novas (SQL da migration 20261229150000), cai no jeito antigo: dias em
# premium_until, que liberam os recursos de "premium".
module CouponActivation
  MAX_ATTEMPTS = 10
  NEW_ACCOUNT_WINDOW = 3.days

  module_function

  def call(user, raw_code)
    code = raw_code.to_s.strip.upcase
    return failure("Digite o código do cupom.") if code.blank?
    return failure("Muitas tentativas. Tente de novo daqui a uma hora.") if too_many_attempts?(user)

    coupon = Coupon.find_by(code: code)
    return miss(user, "Cupom inválido ou expirado.") unless coupon&.active? && (coupon.expires_at.nil? || coupon.expires_at.future?)
    return failure("Este cupom ainda não começou a valer.") unless coupon.started?
    return failure("Você já usou este cupom.") if user.user_coupons.exists?(coupon: coupon)
    return failure("Este cupom é só para contas novas.") if coupon.try(:new_accounts_only) && !new_account?(user)
    return miss(user, "Este cupom é de outra pessoa.") if coupon.try(:target_email).present? && coupon.target_email.casecmp(user.email.to_s) != 0

    granted = coupon.granted_plan
    new_style = granted && User.column_names.include?("coupon_plan_until")

    result = nil
    Coupon.transaction do
      coupon.lock!
      unless coupon.available?
        result = failure("As vagas deste cupom acabaram.")
        raise ActiveRecord::Rollback
      end

      ends_at = if new_style
        base = user.coupon_plan_id == granted.id && user.coupon_plan_until&.future? ? user.coupon_plan_until : Time.current
        base + coupon.duration_days.days
      else
        [ user.premium_until || Time.current, Time.current ].max + coupon.duration_days.days
      end

      if new_style
        user.update_columns(coupon_plan_id: granted.id, coupon_plan_until: ends_at, updated_at: Time.current)
      else
        user.update!(premium_until: ends_at)
      end
      coupon.increment_usage!
      attrs = { coupon: coupon, applied_at: Time.current }
      if UserCoupon.column_names.include?("ends_at")
        attrs.merge!(plan_code: granted&.code, ends_at: ends_at, new_account: new_account?(user))
      end
      user.user_coupons.create!(attrs)
      name = granted&.name || "premium"
      result = { success: true, plan: granted, ends_at: ends_at,
                 message: "Cupom ativado! Você tem o GeoMatch #{name} até #{I18n.l(ends_at, format: '%d/%m/%Y')}." }
    end
    result
  rescue StandardError => e
    Rails.logger.error "[CouponActivation] user=#{user&.id} code=#{raw_code}: #{e.class}: #{e.message}"
    failure("Ocorreu um erro ao ativar o cupom. Tente novamente.")
  end

  def new_account?(user)
    user.created_at.present? && user.created_at > NEW_ACCOUNT_WINDOW.ago
  end

  def attempts_key(user) = "coupon-attempts:#{user.id}"

  def too_many_attempts?(user)
    Rails.cache.read(attempts_key(user)).to_i >= MAX_ATTEMPTS
  end

  # Código que não existe conta como tentativa (adivinhar código)
  def miss(user, message)
    count = Rails.cache.read(attempts_key(user)).to_i + 1
    Rails.cache.write(attempts_key(user), count, expires_in: 1.hour)
    failure(message)
  end

  def failure(message)
    { success: false, message: message }
  end
end
