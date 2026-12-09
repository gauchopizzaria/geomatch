# Números dos Mimos para a Central (GET /api/v1/admin/mimos/analytics?days=30).
# Conta só mimos com pagamento confirmado (status completed; estornados entram só na taxa
# de estorno). Horários em Brasília.
class MimoAnalytics
  def initialize(days)
    @days = days
    @now = Time.current
  end

  # Como foi pago: saldo da carteira (sem Payment), cartão ou Pix
  def self.method_of(mimo)
    return "wallet" if mimo.payment_id.nil?

    payload = mimo.payment&.mercado_pago_payload
    type = payload.is_a?(Hash) ? payload["payment_type_id"].to_s : ""
    %w[credit_card debit_card prepaid_card].include?(type) ? "card" : "pix"
  end

  # Situação como a Central mostra
  def self.status_of(mimo)
    case mimo.status
    when "pending"  then "pending_payment"
    when "failed"   then "expired"
    when "refunded" then "refunded"
    else
      if mimo.thanked_at.present? then "thanked"
      elsif mimo.receiver_id.nil? && mimo.claimed_at.present? then "claimed"
      else "delivered"
      end
    end
  end

  def call
    current  = done.where(created_at: @days.days.ago..@now)
    previous = done.where(created_at: (@days * 2).days.ago...@days.days.ago)
    rows     = current.includes(:payment, :mimo_item, sender: [], receiver: []).to_a

    count = rows.size
    gmv   = rows.sum(&:price_cents)
    senders = rows.map(&:sender_id).tally
    with_receiver = rows.select(&:receiver_id)
    phone = rows.select(&:guest_invite?)
    refunded = MimoTransaction.where(status: "refunded", created_at: @days.days.ago..@now).count

    {
      period_days: @days,
      kpis: {
        gmv_cents: gmv, gmv_prev_cents: previous.sum(:price_cents).to_i,
        count: count, count_prev: previous.count,
        avg_ticket_cents: count.positive? ? (gmv.to_f / count).round : 0,
        platform_revenue_cents: rows.sum(&:platform_fee_cents),
        senders: senders.size, receivers: with_receiver.map(&:receiver_id).uniq.size,
        thanks_rate: pct(with_receiver.count { |m| m.thanked_at.present? }, with_receiver.size),
        custom_share: pct(rows.count(&:custom?), count),
        phone_gifts: phone.size,
        phone_gift_signup_rate: pct(phone.count { |m| m.claimed_at.present? }, phone.size),
        repeat_senders_pct: pct(senders.count { |_, total| total >= 2 }, senders.size),
        refund_rate: pct(refunded, count + refunded)
      },
      daily: daily(rows),
      by_category: by_category(rows),
      top_items: top_items(rows),
      by_tier: shares(rows.map(&:tier).compact),
      by_method: shares(rows.map { |m| self.class.method_of(m) }),
      by_hour: by_hour(rows),
      flows: flows(with_receiver),
      by_city: by_city(rows)
    }
  end

  private

  def done
    MimoTransaction.completed
  end

  def pct(part, total)
    total.to_f.positive? ? (part.to_f / total * 100).round(1) : 0.0
  end

  # { "simples" => 41, ... } em % inteiros
  def shares(values)
    total = values.size
    values.tally.transform_values { |count| total.positive? ? (count.to_f / total * 100).round : 0 }
  end

  def daily(rows)
    by_day = rows.group_by { |m| m.created_at.in_time_zone("Brasilia").to_date }
    (0...@days).to_a.reverse.map do |back|
      day = (@now - back.days).in_time_zone("Brasilia").to_date
      list = by_day[day] || []
      { date: day.iso8601, count: list.size, gmv_cents: list.sum(&:price_cents) }
    end
  end

  def by_category(rows)
    categories = MimoItem.categories(include_inactive: true).index_by { |c| c[:key] }
    rows.group_by { |m| m.mimo_item&.category || "custom" }.map do |key, list|
      category = categories[key]
      { key: key, name: category ? category[:title] : "Mimo do seu jeito", icon: category ? category[:icon] : "✍️",
        count: list.size, gmv_cents: list.sum(&:price_cents) }
    end.sort_by { |row| -row[:gmv_cents] }
  end

  def top_items(rows)
    categories = MimoItem.categories(include_inactive: true).index_by { |c| c[:key] }
    rows.select(&:mimo_item).group_by(&:mimo_item).map do |item, list|
      { id: item.id, name: item.name, icon: item.icon, category: categories[item.category]&.dig(:title),
        count: list.size, gmv_cents: list.sum(&:price_cents) }
    end.sort_by { |row| -row[:count] }.first(10)
  end

  def by_hour(rows)
    hours = Array.new(24, 0)
    rows.each { |m| hours[m.created_at.in_time_zone("Brasilia").hour] += 1 }
    hours
  end

  GENDER = {
    "homem" => "male", "masculino" => "male", "mulher" => "female", "feminino" => "female",
    "não binário" => "non_binary", "nao binario" => "non_binary"
  }.freeze

  def flows(rows)
    pairs = rows.filter_map do |m|
      from = GENDER[m.sender&.gender.to_s.downcase.strip]
      to   = GENDER[m.receiver&.gender.to_s.downcase.strip]
      [ from, to ] if from && to
    end
    total = pairs.size
    pairs.tally.map { |(from, to), count| { from: from, to: to, pct: pct(count, total).round } }.sort_by { |row| -row[:pct] }
  end

  def by_city(rows)
    categories = MimoItem.categories(include_inactive: true).index_by { |c| c[:key] }
    rows.select { |m| m.sender&.city.present? }.group_by { |m| [ m.sender.city, m.sender.state ] }.map do |(city, state), list|
      top = list.filter_map { |m| m.mimo_item&.category }.tally.max_by { |_, count| count }&.first
      { city: city, state: state, gmv_cents: list.sum(&:price_cents), top_category: categories[top]&.dig(:title) || "—" }
    end.sort_by { |row| -row[:gmv_cents] }.first(8)
  end
end
