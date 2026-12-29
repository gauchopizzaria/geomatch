# Números por cidade para a Central (tela Cidades, Comunicação, Mercado e Mimos).
# A métrica de "liquidez" de um app de proximidade é avg_people_within_radius: em média,
# quantas outras pessoas ativas na semana estavam a até 300 m de cada pessoa ativa.
class CityStats
  RADIUS_M      = 300
  SAMPLE_LIMIT  = 400 # pessoas ativas por cidade usadas no cálculo do raio (custo O(n²))
  EARTH_RADIUS  = 6_371_000.0

  def self.call
    new.call
  end

  def call
    users = User.where(banned_at: nil).where.not(city: [ nil, "" ])
    grouped = users.group(:city, :state).count
    return [] if grouped.empty?

    week   = 7.days.ago
    totals = {
      active:   users.where("last_seen_at > ?", week).group(:city, :state).count,
      online:   users.where("last_seen_at > ?", User::ONLINE_WINDOW.ago).group(:city, :state).count,
      new:      users.where("created_at > ?", week).group(:city, :state).count,
      verified: users.where(verified: true).group(:city, :state).count,
      female:   users.where(gender: %w[Mulher mulher Feminino]).group(:city, :state).count,
      paying:   AdminMetrics.paying_users.where.not(city: [ nil, "" ]).group(:city, :state).count,
      center:   users.where.not(latitude: nil).group(:city, :state).pluck(:city, :state, Arel.sql("AVG(latitude)"), Arel.sql("AVG(longitude)"))
                     .to_h { |city, state, lat, lng| [ [ city, state ], [ lat.to_f, lng.to_f ] ] },
      gmv:      MimoTransaction.completed.where(created_at: 30.days.ago..).joins(:sender)
                               .group("users.city", "users.state").sum(:price_cents),
      matched:  matched_active_by_city(users, week)
    }

    grouped.map do |(city, state), count|
      key = [ city, state ]
      active = totals[:active][key].to_i
      lat, lng = totals[:center][key]
      {
        city: city, state: state, lat: lat&.round(5), lng: lng&.round(5),
        users: count, active_7d: active, online_now: totals[:online][key].to_i, new_7d: totals[:new][key].to_i,
        density_per_km2: nil,
        avg_people_within_radius: people_within_radius(users.where(city: city, state: state), week),
        match_rate: pct(totals[:matched][key].to_i, active),
        verified_pct: pct(totals[:verified][key].to_i, count),
        female_pct: pct(totals[:female][key].to_i, count),
        paying_pct: pct(totals[:paying][key].to_i, count),
        mimo_gmv_30d_cents: totals[:gmv][key].to_i
      }
    end.sort_by { |row| -row[:users] }
  end

  private

  def pct(part, total)
    total.to_f.positive? ? (part.to_f / total * 100).round(1) : 0.0
  end

  # Ativos na semana que tiveram match no mês, por cidade
  def matched_active_by_city(users, week)
    matched_ids = Match.where(created_at: 30.days.ago..).pluck(:user_id, :matched_user_id).flatten.uniq
    return {} if matched_ids.empty?

    users.where("last_seen_at > ?", week).where(id: matched_ids).group(:city, :state).count
  end

  def people_within_radius(scope, week)
    points = scope.where("last_seen_at > ?", week).where.not(latitude: nil, longitude: nil)
                  .order(last_seen_at: :desc).limit(SAMPLE_LIMIT).pluck(:latitude, :longitude)
    return 0.0 if points.size < 2

    near = points.each_with_index.sum do |(lat, lng), index|
      points.each_with_index.count { |(lat2, lng2), other| other != index && distance(lat, lng, lat2, lng2) <= RADIUS_M }
    end
    (near.to_f / points.size).round(1)
  end

  def distance(lat1, lng1, lat2, lng2)
    rad = Math::PI / 180
    dlat = (lat2 - lat1) * rad
    dlng = (lng2 - lng1) * rad
    a = Math.sin(dlat / 2)**2 + Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * Math.sin(dlng / 2)**2
    2 * EARTH_RADIUS * Math.asin(Math.sqrt(a))
  end
end
