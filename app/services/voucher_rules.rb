# Vouchers de parceiro (item 16 do documento do painel do ADM 2). Tudo que mexe com o
# voucher passa por aqui, com transação e trava de linha:
#
#   issue!(mimo_transaction)  → depois do pagamento confirmado (Pix, cartão ou saldo):
#                               gera o código e NÃO credita a carteira de quem recebe
#   redeem!(partner, code)    → a loja confirma a entrega (só os vouchers dela, uma vez só)
#   warn_expiring! / expire_due! → aviso 7 dias antes; vencido sem uso vira saldo para quem
#                               recebeu ou volta para quem enviou (o que o dono escolheu no mimo)
#   cancel_for_refund!(mt)    → estorno do Mimo cancela o voucher; já retirado, não estorna
#                               sozinho (o dono decide)
#   mark_paid!(...)           → só dono e financeiro marcam o parceiro como pago
#
# Nasce DESLIGADO (AppConfig vouchers_enabled): os Termos 9.1 e 9.2 precisam mudar antes.
module VoucherRules
  class Error < StandardError; end
  WARN_BEFORE = 7.days

  module_function

  def available?
    Voucher.available? && MimoItem.column_names.include?("reward_kind")
  rescue ActiveRecord::ActiveRecordError
    false
  end

  def enabled?
    available? && AppConfig.available? && AppConfig.get("vouchers_enabled", false) == true
  end

  # nil = sem limite; 0 = acabou
  def stock_left(item)
    return nil unless available?

    if item.codes_source == "partner_list"
      PartnerCode.free.where(mimo_item_id: item.id).count
    elsif item.max_quantity.present?
      [ item.max_quantity - Voucher.where(mimo_item_id: item.id).where.not(status: "canceled").count, 0 ].max
    end
  end

  # Dentro da transação do pagamento. Sem estoque na hora (corrida com outra compra), o
  # valor vira saldo para quem recebeu, como um mimo comum — ninguém paga por nada.
  def issue!(mimo_transaction)
    item = MimoItem.lock.find(mimo_transaction.mimo_item_id)
    code = nil
    if item.codes_source == "partner_list"
      partner_code = PartnerCode.free.where(mimo_item_id: item.id).order(:id).lock("FOR UPDATE SKIP LOCKED").first
      return credit_receiver_instead!(mimo_transaction, "a lista de códigos da loja acabou") unless partner_code

      code = Voucher.normalize(partner_code.code)
    elsif item.max_quantity.present? && stock_left(item).to_i <= 0
      return credit_receiver_instead!(mimo_transaction, "a quantidade máxima acabou")
    end

    voucher = Voucher.create!(
      mimo_transaction_id: mimo_transaction.id, mimo_item_id: item.id, partner_id: item.partner_id,
      sender_id: mimo_transaction.sender_id, receiver_id: mimo_transaction.receiver_id,
      code: code.presence || Voucher.generate_code, status: "issued",
      expires_at: item.voucher_valid_days.to_i.days.from_now.end_of_day,
      partner_payout_cents: item.partner_payout_cents.to_i
    )
    partner_code&.update!(voucher_id: voucher.id)
    voucher
  end

  def credit_receiver_instead!(mimo_transaction, why)
    credit_wallet!(mimo_transaction.receiver, mimo_transaction.receiver_value_cents, earned: true)
    Rails.logger.warn "[VoucherRules] mimo_transaction=#{mimo_transaction.id}: #{why} — virou saldo para quem recebeu"
    nil
  end

  # A loja lê o código. Devolve { ok:, voucher:, error: }
  def lookup(partner, raw_code)
    voucher = partner.vouchers.find_by(code: Voucher.normalize(raw_code))
    return { ok: false, error: "Código não encontrado nesta loja." } unless voucher

    { ok: true, voucher: voucher }
  end

  def redeem!(partner, raw_code)
    result = nil
    Voucher.transaction do
      voucher = partner.vouchers.lock.find_by(code: Voucher.normalize(raw_code))
      result = if voucher.nil? then { ok: false, error: "Código não encontrado nesta loja." }
      elsif voucher.redeemed? then { ok: false, error: "Este voucher já foi retirado em #{I18n.l(voucher.redeemed_at, format: '%d/%m/%Y %H:%M')}.", voucher: voucher }
      elsif !voucher.issued? then { ok: false, error: "Este voucher não vale mais (#{voucher.status_label.downcase}).", voucher: voucher }
      elsif voucher.expired? then { ok: false, error: "Este voucher venceu em #{I18n.l(voucher.expires_at, format: '%d/%m/%Y')}.", voucher: voucher }
      else
        voucher.update!(status: "redeemed", redeemed_at: Time.current)
        { ok: true, voucher: voucher }
      end
    end
    notify(result[:voucher].receiver, result[:voucher], "Você retirou #{result[:voucher].mimo_item.name} na #{partner.name}.") if result[:ok]
    result
  end

  # Aviso 7 dias antes de vencer (uma vez)
  def warn_expiring!
    return 0 unless available?

    count = 0
    Voucher.open.where(expiry_warned_at: nil).where("expires_at <= ? AND expires_at > ?", WARN_BEFORE.from_now, Time.current).find_each do |voucher|
      voucher.update_columns(expiry_warned_at: Time.current)
      notify(voucher.receiver, voucher, "Seu voucher de #{voucher.mimo_item.name} vence em #{I18n.l(voucher.expires_at.to_date, format: '%d/%m')}. Retire na #{voucher.partner.name}.")
      count += 1
    end
    count
  end

  # Vencidos sem uso: saldo para quem recebeu ou volta para quem enviou
  def expire_due!
    return 0 unless available?

    count = 0
    Voucher.open.where("expires_at <= ?", Time.current).find_each do |stale|
      Voucher.transaction do
        voucher = Voucher.lock.find(stale.id)
        next unless voucher.issued?

        mt = voucher.mimo_transaction
        if voucher.mimo_item.expiry_action == "refund" && voucher.sender
          credit_wallet!(voucher.sender, refund_cents(mt))
          voucher.update!(status: "returned", resolution: "refund", resolved_at: Time.current)
        elsif voucher.receiver
          credit_wallet!(voucher.receiver, mt.receiver_value_cents, earned: true)
          voucher.update!(status: "converted", resolution: "balance", resolved_at: Time.current)
        else
          next # conta encerrada: fica para o dono decidir
        end
        count += 1
      end
    end
    count
  end

  # Quanto volta para quem enviou: o que a GeoMatch recebeu (sem a taxa do cartão/Pix)
  def refund_cents(mimo_transaction)
    [ mimo_transaction.price_cents.to_i - mimo_transaction.mp_fee_cents.to_i, 0 ].max
  end

  # MimoRefundService, antes de estornar. Retirado (ou já resolvido) → não estorna sozinho.
  def check_refundable!(mimo_transaction)
    voucher = voucher_for(mimo_transaction)
    return nil unless voucher
    return voucher if voucher.issued?

    raise Error, "O voucher já foi retirado na loja: o estorno não é automático. Decida com o parceiro." if voucher.redeemed?

    raise Error, "O voucher já foi resolvido (#{voucher.status_label.downcase}): o estorno não é automático."
  end

  def cancel_for_refund!(mimo_transaction)
    voucher = voucher_for(mimo_transaction)
    return unless voucher

    voucher.lock!
    raise Error, "O voucher mudou durante o estorno. Tente de novo." unless voucher.issued?

    voucher.update!(status: "canceled", resolution: "refund", resolved_at: Time.current)
    voucher.partner_code&.update!(voucher_id: nil) # código da loja volta para a lista
  end

  def voucher_for(mimo_transaction)
    available? ? Voucher.find_by(mimo_transaction_id: mimo_transaction.id) : nil
  end

  # Só dono e financeiro (checado no controller também)
  def mark_paid!(partner:, voucher_ids:, admin:, reference: nil)
    raise Error, "Só o dono e o financeiro marcam o parceiro como pago." unless AdminRoles.role_of(admin).in?(%w[owner finance])

    Voucher.transaction do
      vouchers = partner.vouchers.owed.where(id: voucher_ids).lock.to_a
      raise Error, "Nenhum voucher retirado a pagar." if vouchers.empty?

      Voucher.where(id: vouchers.map(&:id)).update_all(partner_paid_at: Time.current, partner_paid_by_id: admin.id,
                                                        partner_payout_ref: reference.to_s.strip.first(120).presence, updated_at: Time.current)
      { count: vouchers.size, cents: vouchers.sum(&:partner_payout_cents) }
    end
  end

  def credit_wallet!(user, cents, earned: false)
    return if user.nil? || cents.to_i <= 0

    wallet = user.wallet || user.create_wallet!
    wallet.with_lock do
      attrs = { balance_cents: wallet.balance_cents + cents }
      attrs[:lifetime_earned_cents] = wallet.lifetime_earned_cents + cents if earned
      wallet.update!(attrs)
    end
  end

  def notify(user, voucher, text)
    return unless user

    notification = Notification.create!(recipient: user, actor: voucher.sender || user, action: text, notifiable: voucher.mimo_transaction)
    NotificationBroadcastJob.perform_later(notification)
  rescue StandardError => e
    Rails.logger.warn "[VoucherRules.notify] voucher=#{voucher&.id}: #{e.class}: #{e.message}"
  end

  # Conferência diária: o que está emitido (a retirar) e o que falta pagar a cada parceiro
  def reconciliation
    return nil unless available?

    owed = Voucher.owed.group(:partner_id).sum(:partner_payout_cents)
    open = Voucher.open.group(:partner_id).sum(:partner_payout_cents)
    names = Partner.where(id: (owed.keys + open.keys).uniq).pluck(:id, :name).to_h
    {
      owed_cents: owed.values.sum, open_cents: open.values.sum,
      partners: names.map { |id, name| { id: id, name: name, owed_cents: owed[id].to_i, open_cents: open[id].to_i } }
    }
  end
end
