class AccountDeletionMailer < ApplicationMailer
  SUPPORT_EMAIL = "suporte@geomatchbr.com".freeze

  # Solicitação pública de exclusão de conta (exigência Google Play).
  # reply_to aponta para o email informado, para o suporte responder direto.
  # Só é enviado depois que a pessoa confirmou pelo link do e-mail (confirm_request):
  # a posse da conta está comprovada. blockers: o que AccountClosure aponta (saldo,
  # saque em andamento, Mimos enviados) — a equipe resolve antes de apagar.
  def request_deletion(name:, email:, reason: nil, user_id: nil, blockers: [])
    @name     = name
    @email    = email
    @reason   = reason.presence || "Não informado"
    @user_id  = user_id
    @blockers = Array(blockers)

    mail(
      to:       SUPPORT_EMAIL,
      reply_to: email,
      subject:  "Solicitação de Exclusão de Conta - GeoMatch"
    )
  end

  # Página pública de exclusão: link para a própria pessoa confirmar que a conta é dela
  def confirm_request(user:, url:)
    @url  = url
    @name = user.first_name

    mail(to: user.email, subject: "Confirme a exclusão da sua conta - GeoMatch")
  end

  # Alerta do CancelPreapprovalJob: a assinatura de cartão de uma conta encerrada/banida
  # não foi cancelada no Mercado Pago depois de todas as tentativas. Sem dados pessoais:
  # só os ids para achar a assinatura no painel do Mercado Pago.
  def subscription_cancel_failed(preapproval_id:, user_id:, reason:, error:)
    @preapproval_id = preapproval_id
    @user_id        = user_id
    @reason         = reason
    @error          = error

    mail(to: SUPPORT_EMAIL, subject: "[ALERTA] Assinatura não cancelada no Mercado Pago - GeoMatch")
  end
end
