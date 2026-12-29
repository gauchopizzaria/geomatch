# Vouchers de parceiro (item 16 do painel do ADM 2), todo dia: avisa quem tem voucher que
# vence em 7 dias e resolve os vencidos sem uso (vira saldo para quem recebeu ou volta
# para quem enviou, como o dono escolheu no mimo). Sem as tabelas, não faz nada.
class VoucherExpiryJob < ApplicationJob
  queue_as :default

  def perform
    return unless VoucherRules.available?

    warned = VoucherRules.warn_expiring!
    expired = VoucherRules.expire_due!
    totals = VoucherRules.reconciliation
    Rails.logger.info "[VoucherExpiryJob] avisados=#{warned} vencidos=#{expired} " \
                      "a_pagar_parceiros=#{totals[:owed_cents]} emitidos_a_retirar=#{totals[:open_cents]}"
  end
end
