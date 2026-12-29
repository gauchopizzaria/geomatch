# Quando um anúncio entra (item 17 do documento do painel do ADM 2).
#
# Início: o servidor conta as pessoas passadas ("Dar um oi" + "Pular" — o contador dos 47
# ois não serve, porque só conta os ois). Depois da 13ª, 26ª e 39ª pessoa entra um anúncio,
# no máximo 3 a cada 5 horas. O contador volta ao zero a cada 5 horas, também no Plus e no
# Gold. Os números (13, 3 e os 5 segundos para pular) mudam pela Central (AppConfig).
#
# Mimos: um anúncio fixo no topo do catálogo, sempre que a tela abre (não entra nos 3).
#
# Gold que escolheu "Não ver anúncios" (User#ads_hidden?) não vê nenhum. Se o Gold vencer,
# os anúncios voltam. Sem anúncio no ar (ou sem a tabela), a pessoa só vê a próxima pessoa.
module AdSlot
  WINDOW = Plan::LIKES_WINDOW # 5 horas
  DEFAULTS = { "ads_every_people" => 13, "ads_max_per_window" => 3, "ads_skip_seconds" => 5 }.freeze

  module_function

  def available?
    Ad.available? && User.column_names.include?("ad_swipes_count")
  rescue ActiveRecord::ActiveRecordError
    false
  end

  def settings
    stored = AppConfig.available? ? AppConfig.app_settings : {}
    DEFAULTS.to_h { |key, default| [ key, stored[key].presence&.to_i || default ] }
  end

  def every = [ settings["ads_every_people"], 1 ].max
  def max_per_window = [ settings["ads_max_per_window"], 0 ].max
  def skip_seconds = settings["ads_skip_seconds"].clamp(0, 30)

  # "Dar um oi" ou "Pular" no Início
  def record_swipe!(user)
    return unless available? && user

    user.with_lock do
      reset_window!(user) if stale?(user)
      user.update_columns(ad_swipes_count: user.ad_swipes_count.to_i + 1)
    end
  rescue StandardError => e
    Rails.logger.warn "[AdSlot.record_swipe!] user=#{user&.id}: #{e.class}: #{e.message}"
  end

  # Anúncio que entra agora no Início (ou nil = mostra a próxima pessoa)
  def home_ad_for(user)
    return nil unless available? && user && !user.ads_hidden?

    user.with_lock do
      reset_window!(user) if stale?(user)
      earned = [ user.ad_swipes_count.to_i / every, max_per_window ].min
      next nil if user.ads_shown_count.to_i >= earned

      ad = pick(Ad.for(user, "home"))
      user.update_columns(ads_shown_count: user.ads_shown_count.to_i + 1) if ad
      ad
    end
  rescue StandardError => e
    Rails.logger.warn "[AdSlot.home_ad_for] user=#{user&.id}: #{e.class}: #{e.message}"
    nil
  end

  def mimos_ad_for(user)
    return nil unless Ad.available? && user && !user.ads_hidden?

    pick(Ad.for(user, "mimos"))
  rescue StandardError => e
    Rails.logger.warn "[AdSlot.mimos_ad_for] user=#{user&.id}: #{e.class}: #{e.message}"
    nil
  end

  # "Por que não aparece?" da Central: as mesmas regras acima, explicadas para uma pessoa.
  # Só lê: não mexe no contador nem gasta anúncio.
  def explain(user)
    counter_ready = available?
    fresh = counter_ready && !stale?(user)
    {
      counter_ready: counter_ready,
      hidden: user.ads_hidden?,
      settings: settings,
      swipes: fresh ? user.ad_swipes_count.to_i : 0,
      shown: fresh ? user.ads_shown_count.to_i : 0,
      resets_at: (user.ad_swipes_window_at + WINDOW if fresh),
      ads: Ad.not_archived.with_attached_media.order(created_at: :desc).limit(50).map { |ad| explain_ad(ad, user) }
    }
  end

  def explain_ad(ad, user)
    misses = []
    case ad.status
    when "paused" then misses << "está pausado"
    when "scheduled" then misses << "só começa em #{I18n.l(ad.starts_at.in_time_zone, format: '%d/%m às %H:%M')}"
    when "ended" then misses << "terminou em #{I18n.l(ad.ends_at.in_time_zone, format: '%d/%m às %H:%M')}"
    end
    misses << "não tem imagem nem vídeo" unless ad.media.attached?
    misses.concat(ad.target_misses(user))
    { id: ad.id, title: ad.title, brand: ad.brand, placement: ad.placement, placement_label: Ad::PLACEMENTS[ad.placement],
      status: ad.status, media_kind: ad.media_kind, impressions: ad.impressions_count.to_i, misses: misses }
  end

  # Entre os que estão no ar, o que apareceu menos vezes (divide os espaços entre as marcas)
  def pick(ads)
    ads.min_by { |ad| [ ad.impressions_count.to_i, ad.id ] }
  end

  def stale?(user)
    user.ad_swipes_window_at.nil? || user.ad_swipes_window_at <= WINDOW.ago
  end

  def reset_window!(user)
    user.update_columns(ad_swipes_count: 0, ads_shown_count: 0, ad_swipes_window_at: Time.current)
  end
end
