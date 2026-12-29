# Aviso de conta banida (item 10 do documento do painel): e-mail e notificação no
# celular com o motivo e, se houver saldo, o valor e o prazo de 48 horas para sacar.
class BanNoticeJob < ApplicationJob
  queue_as :default

  def perform(user_id, reason = nil)
    user = User.find_by(id: user_id)
    return unless user&.banned?

    UserMailer.account_banned(user.id, reason).deliver_now
    push(user)
  rescue StandardError => e
    Rails.logger.error "[BanNoticeJob] user=#{user_id}: #{e.class}: #{e.message}"
  end

  private

  def push(user)
    body = if user.ban_withdraw_window?
      "Você tem #{Money.new(user.ban_balance_cents, 'BRL').format} na carteira. Saque até #{I18n.l(user.ban_withdraw_deadline, format: '%d/%m às %Hh%M')}."
    else
      "Toque para ver o motivo."
    end
    sender = BulkPushSender.new(title: "Sua conta foi suspensa", body: body, url: "/conta/suspensa", tag: "account-banned")
    sender.deliver([ user ])
  rescue StandardError => e
    Rails.logger.error "[BanNoticeJob] push falhou: #{e.class}: #{e.message}"
  ensure
    sender&.close
  end
end
