# Relatório agregado e anônimo de uma cidade para parceiros (tela "Mercado e parceiros").
# Regra de privacidade: nenhum recorte com menos de MIN_GROUP_SIZE pessoas (k-anonimato)
# e nunca conteúdo de mensagens.
class MarketReport
  MIN_GROUP_SIZE = 50

  def self.call(city:, days:)
    new(city, days).call
  end

  def initialize(city, days)
    @city = city
    @days = days
  end

  def call
    users = User.where(banned_at: nil)
    users = users.where(city: @city) if @city.present?
    state = users.where.not(state: nil).group(:state).count.max_by { |_, total| total }&.first
    total = users.count

    base = { city: @city.presence || "Todas as cidades", state: state, period_days: @days, min_group_size: MIN_GROUP_SIZE }
    return base.merge(insufficient: true, audience: { total: total }) if total < MIN_GROUP_SIZE

    active = users.where("last_seen_at > ?", @days.days.ago)
    base.merge(
      audience: {
        total: total,
        active_30d: active.count,
        female_pct: share(users.where(gender: %w[Mulher mulher Feminino]).count, total),
        verified_pct: share(users.where(verified: true).count, total)
      },
      age: age_buckets(users),
      peak_hours: peak_hours(active),
      interests: interests(users),
      mimo_demand: mimo_demand(users),
      top_mimos: mimo_demand(users).first(5).map { |row| row.slice(:name, :icon) }
    )
  end

  private

  def share(part, total)
    total.positive? ? (part.to_f / total * 100).round(1) : 0.0
  end

  # Faixas com menos de MIN_GROUP_SIZE pessoas viram "—" (nil)
  def age_buckets(users)
    buckets = { "18–24" => 0, "25–34" => 0, "35–44" => 0, "45+" => 0 }
    users.where.not(birthdate: nil).pluck(:birthdate).each do |date|
      age = ((Date.current - date) / 365.25).floor
      key = age < 25 ? "18–24" : age < 35 ? "25–34" : age < 45 ? "35–44" : "45+"
      buckets[key] += 1
    end
    total = buckets.values.sum
    buckets.transform_values { |count| count >= MIN_GROUP_SIZE ? share(count, total).round : nil }
  end

  # Horários (Brasília) com mais gente ativa, pelo último acesso
  def peak_hours(active)
    hours = Array.new(24, 0)
    active.where.not(last_seen_at: nil).pluck(:last_seen_at).each { |time| hours[time.in_time_zone("Brasilia").hour] += 1 }
    hours.each_with_index.sort_by { |count, _| -count }.first(3).select { |count, _| count >= MIN_GROUP_SIZE }
         .map { |count, hour| { label: format("%02dh–%02dh", hour, (hour + 1) % 24), idx: hour, count: count } }
  end

  def interests(users)
    counts = Hash.new(0)
    users.where.not(hobbies: [ nil, "" ]).pluck(:hobbies).each do |text|
      text.split(",").map { |hobby| hobby.strip.capitalize }.reject(&:blank?).uniq.each { |hobby| counts[hobby] += 1 }
    end
    total = users.count
    counts.select { |_, count| count >= MIN_GROUP_SIZE }.sort_by { |_, count| -count }.first(8).map { |name, count| [ name, share(count, total).round ] }
  end

  def mimo_demand(users)
    rows = MimoTransaction.completed.where(created_at: @days.days.ago.., sender_id: users.select(:id))
                          .where.not(mimo_item_id: nil).group(:mimo_item_id).count
    total = rows.values.sum
    return [] if total < MIN_GROUP_SIZE

    items = MimoItem.where(id: rows.keys).index_by(&:id)
    rows.sort_by { |_, count| -count }.first(8).filter_map do |item_id, count|
      item = items[item_id]
      item && { name: item.name, icon: item.icon, share: share(count, total).round }
    end
  end
end
