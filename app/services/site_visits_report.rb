# Números da tela Visitas da Central para um período, comparados com o período anterior
# de mesmo tamanho. Só números somados: nenhum nome de quem visitou (o nome só existe
# quando a pessoa cria conta, e mesmo assim a tela não mostra).
#
#   SiteVisitsReport.new(from: 7.days.ago.to_date, to: Date.current).as_json
class SiteVisitsReport
  TZ = "America/Sao_Paulo".freeze
  WEEKDAYS = %w[Dom Seg Ter Qua Qui Sex Sáb].freeze

  attr_reader :from, :to

  def self.period(preset, from: nil, to: nil)
    today = Time.zone.today
    case preset.to_s
    when "today" then [ today, today ]
    when "30d"   then [ today - 29, today ]
    when "custom"
      a = (Date.iso8601(from.to_s) rescue nil)
      b = (Date.iso8601(to.to_s) rescue nil)
      a && b && a <= b && (b - a) <= 366 ? [ a, [ b, today ].min ] : [ today - 6, today ]
    else [ today - 6, today ]
    end
  end

  def initialize(from:, to:)
    @from = from
    @to = to
  end

  def range
    from.in_time_zone.beginning_of_day..to.in_time_zone.end_of_day
  end

  def prev_range
    days = (to - from).to_i + 1
    (from - days).in_time_zone.beginning_of_day..(from - 1).in_time_zone.end_of_day
  end

  def visits(r = range)
    Ahoy::Visit.where(started_at: r)
  end

  def events(name, r = range)
    Ahoy::Event.where(name: name, time: r)
  end

  def as_json(*)
    v = visits
    {
      from: from.iso8601, to: to.iso8601,
      kpis: kpis,
      daily: daily,
      sources: by_source(v),
      links: links,
      cities: cities(v),
      devices: devices(v),
      pages: pages,
      sections: sections,
      scroll: scroll,
      hours: hours(v),
      clicks: clicks,
      video: video,
      shares: shares(v),
      funnel: funnel
    }
  end

  # ── KPIs com o período anterior ──
  def kpis
    cur = summary(range)
    prev = summary(prev_range)
    cur.merge(prev.transform_keys { |k| :"#{k}_prev" }).merge(online_now: self.class.online_now)
  end

  def summary(r)
    v = visits(r)
    signups = signup_ids(r)
    {
      visits: v.count,
      visitors: v.distinct.count(:visitor_token),
      avg_seconds: avg_seconds(r),
      signups: signups.size,
      subscribed: subscribed_count(signups, r)
    }
  end

  def self.online_now
    Ahoy::Event.where(time: SiteVisits::ONLINE_WINDOW.ago..).distinct.count(:visit_id)
  end

  # Tempo médio por visita: soma dos "time" de cada visita
  def avg_seconds(r)
    per_visit = Ahoy::Event.where(name: "time", time: r).group(:visit_id)
                           .sum(Arel.sql("LEAST(COALESCE((properties->>'seconds')::int, 0), 3600)"))
    per_visit.empty? ? 0 : (per_visit.values.sum.to_f / per_visit.size).round
  end

  # Quem criou conta numa visita do período (a visita ficou ligada à conta no cadastro)
  def signup_ids(r)
    ids = visits(r).where.not(user_id: nil).distinct.pluck(:user_id)
    return [] if ids.empty?

    User.where(id: ids, created_at: r.begin..(r.end + 1.day)).pluck(:id)
  end

  def subscribed_count(user_ids, r)
    return 0 if user_ids.empty?

    Payment.approved.where(user_id: user_ids, payment_type: %w[plan_purchase subscription_charge])
           .where("payments.created_at >= ?", r.begin).distinct.count(:user_id)
  rescue StandardError
    0
  end

  def daily
    counts = visits.group(Arel.sql("DATE((started_at AT TIME ZONE 'UTC') AT TIME ZONE '#{TZ}')")).count
    visitors = visits.group(Arel.sql("DATE((started_at AT TIME ZONE 'UTC') AT TIME ZONE '#{TZ}')")).distinct.count(:visitor_token)
    (from..to).map { |d| { date: d.iso8601, visits: counts[d].to_i, visitors: visitors[d].to_i } }
  end

  def by_source(v)
    counts = v.group(:source).count
    signups = v.where.not(user_id: nil).where(user_id: signup_ids(range)).group(:source).distinct.count(:user_id)
    SiteVisits::SOURCES.map { |key, label| { key: key, label: label, visits: counts[key].to_i, signups: signups[key].to_i } }
                       .reject { |row| row[:visits].zero? && row[:signups].zero? }
                       .sort_by { |row| -row[:visits] }
  end

  def links
    return [] unless SiteLink.available?

    counts = visits.where.not(site_link_id: nil).group(:site_link_id).count
    signups = visits.where.not(site_link_id: nil).where(user_id: signup_ids(range)).group(:site_link_id).distinct.count(:user_id)
    SiteLink.order(created_at: :desc).map do |link|
      { id: link.id, name: link.name, kind: link.kind_label, visits: counts[link.id].to_i, signups: signups[link.id].to_i }
    end
  end

  def cities(v)
    v.where.not(city: nil).group(:city, :region).order(Arel.sql("COUNT(*) DESC")).limit(15).count
     .map { |(city, region), n| { city: city, state: region, visits: n } }
  end

  def devices(v)
    rows = v.group(Arel.sql(<<~SQL.squish)).count
      CASE WHEN os = 'iOS' OR os = 'iPadOS' THEN 'iphone'
           WHEN os = 'Android' THEN 'android'
           WHEN device_type = 'Desktop' THEN 'computer'
           ELSE 'other' END
    SQL
    { "iphone" => "iPhone", "android" => "Android", "computer" => "Computador", "other" => "Outros" }
      .map { |key, label| { key: key, label: label, visits: rows[key].to_i } }
  end

  def pages
    events("$view").group(Arel.sql("properties->>'page'")).order(Arel.sql("COUNT(*) DESC")).limit(12).count
                   .map { |page, n| { page: page, views: n } }
  end

  # Até onde as pessoas chegam na página inicial: visitas que viram cada seção
  def sections
    home_visits = events("$view").where("properties->>'page' = '/'").distinct.count(:visit_id)
    rows = events("section").where("properties->>'page' = '/'").group(Arel.sql("properties->>'section'")).distinct.count(:visit_id)
    { home_visits: home_visits, items: rows.map { |name, n| { section: name, visits: n } }.sort_by { |r| -r[:visits] } }
  end

  def scroll
    home_visits = events("$view").where("properties->>'page' = '/'").distinct.count(:visit_id)
    reached = events("scroll").where("properties->>'page' = '/'").group(Arel.sql("(properties->>'depth')::int")).distinct.count(:visit_id)
    { home_visits: home_visits, depths: SiteVisits::SCROLL_DEPTHS.map { |d| { depth: d, visits: reached[d].to_i } } }
  end

  # Visitas por dia da semana × hora (horário de Brasília)
  def hours(v)
    local = "(started_at AT TIME ZONE 'UTC') AT TIME ZONE '#{TZ}'"
    rows = v.group(Arel.sql("EXTRACT(DOW FROM #{local})::int"), Arel.sql("EXTRACT(HOUR FROM #{local})::int")).count
    { weekdays: WEEKDAYS, grid: (0..6).map { |d| (0..23).map { |h| rows[[ d, h ]].to_i } } }
  end

  def clicks
    rows = events("click").group(Arel.sql("properties->>'target'")).count
    SiteVisits::CLICK_TARGETS.map { |key, label| { key: key, label: label, clicks: rows[key].to_i } }
  end

  def video
    rows = events("video").group(Arel.sql("properties->>'action'")).distinct.count(:visit_id)
    { plays: rows["play"].to_i, completes: rows["complete"].to_i }
  end

  def shares(v)
    rows = events("share").group(Arel.sql("properties->>'channel'")).count
    arrived = v.where(source: "share").group(:utm_medium).count
    SiteVisits::SHARE_CHANNELS.map { |key, label| { key: key, label: label, clicks: rows[key].to_i, visits: arrived[key].to_i } }
  end

  def funnel
    s = summary(range)
    downloads = events("click").where("properties->>'target' IN ('ios','android')").distinct.count(:visit_id)
    [
      { key: "visits", label: "Visitas", count: s[:visits] },
      { key: "download", label: "Tocaram em baixar", count: downloads },
      { key: "signup", label: "Criaram conta", count: s[:signups] },
      { key: "paid", label: "Assinaram", count: s[:subscribed] }
    ]
  end

  # Planilha: um dia por linha + origem do período
  def to_csv
    require "csv"
    CSV.generate(col_sep: ";") do |csv|
      csv << [ "GeoMatch · visitas do site", "#{from.strftime('%d/%m/%Y')} a #{to.strftime('%d/%m/%Y')}" ]
      csv << []
      csv << %w[Data Visitas Visitantes]
      daily.each { |d| csv << [ Date.iso8601(d[:date]).strftime("%d/%m/%Y"), d[:visits], d[:visitors] ] }
      csv << []
      csv << [ "Origem", "Visitas", "Criaram conta" ]
      by_source(visits).each { |r| csv << [ r[:label], r[:visits], r[:signups] ] }
      csv << []
      csv << [ "Link de divulgação", "Tipo", "Visitas", "Criaram conta" ]
      links.each { |r| csv << [ r[:name], r[:kind], r[:visits], r[:signups] ] }
      csv << []
      csv << [ "Clique", "Toques" ]
      clicks.each { |r| csv << [ r[:label], r[:clicks] ] }
      csv << []
      k = kpis
      csv << [ "Tempo médio no site (s)", k[:avg_seconds] ]
      csv << [ "Criaram conta", k[:signups] ]
      csv << [ "Assinaram", k[:subscribed] ]
    end
  end
end
