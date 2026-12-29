# Muda as regras de um plano pela tela "Free, Plus e Gold" (item 14 do painel do ADM 2).
#
#   PlanRules.update!(plan, { "price_cents" => 2990, "likes_limit" => nil, "messages_limit" => 20,
#                             "features" => { "invisible_mode" => true, "hide_age" => true } }, admin: user)
#
# Se a mudança PIORA o plano pago para quem já paga (menos ois, menos mensagens, perder o
# modo oculto), o valor antigo fica guardado em features["grandfathered"]: quem pagou antes
# continua com ele até renovar (User#plan_rule), e recebe um aviso agora. Preço novo já
# vale só para quem assinar ou renovar. Tudo vai para a Auditoria.
module PlanRules
  # recurso na tela => chave em plans.features
  FEATURES = {
    "invisible_mode"     => "Modo oculto",
    "hide_age"           => "Esconder a idade",
    "hide_ads"           => "Não ver anúncios",
    "see_who_liked_me"   => "Ver quem deu oi",
    "see_who_i_liked"    => "Ver os ois enviados",
    "rewind_profile"     => "Voltar perfil",
    "search_by_distance" => "Explorar cidades",
    "reply_prompts"      => "Responder perguntas do perfil"
  }.freeze

  Result = Struct.new(:ok, :error, :changes, :kept, keyword_init: true)

  module_function

  def snapshot(plan)
    {
      "price_cents" => plan.price_cents.to_i,
      "likes_limit" => plan.likes_limit,
      "messages_limit" => plan.messages_limit,
      "features" => FEATURES.keys.index_with { |key| feature_value(plan, key) }
    }
  end

  def feature_value(plan, key)
    case key
    when "invisible_mode" then plan.allows_invisible?
    when "hide_age"       then plan.allows_hide_age?
    when "hide_ads"       then plan.allows_hide_ads?
    when "reply_prompts"  then plan.allows_reply_prompts?
    else plan.feature?(key)
    end
  end

  # nil/""/"unlimited" = sem limite; número >= 0
  def limit_param(value)
    return nil if value.nil? || value.to_s.strip.empty? || value.to_s == "unlimited"

    Integer(value.to_s, exception: false)&.then { |n| n.negative? ? false : n } || false
  end

  def update!(plan, incoming, admin:)
    before = snapshot(plan)
    incoming = incoming.to_h.deep_stringify_keys
    flags = (plan.features || {}).deep_dup.stringify_keys
    attrs = {}

    if incoming.key?("price_cents") && !plan.free?
      price = Integer(incoming["price_cents"].to_s, exception: false)
      return Result.new(ok: false, error: "Preço inválido.") if price.nil? || price < 100
      attrs[:price_cents] = price
    end

    if incoming.key?("likes_limit")
      likes = limit_param(incoming["likes_limit"])
      return Result.new(ok: false, error: "Ois: escolha sem limite ou um número de 1 para cima.") if likes == false || likes&.zero?
      flags["likes_right_unlimited"] = likes.nil?
      likes.nil? ? flags.delete("likes_right_limit") : flags["likes_right_limit"] = likes
      attrs[:max_likes_per_day] = likes || 0 # a coluna antiga acompanha (0 = sem limite)
    end

    if incoming.key?("messages_limit")
      messages = limit_param(incoming["messages_limit"])
      return Result.new(ok: false, error: "Mensagens: escolha sem limite ou um número de 0 para cima.") if messages == false
      flags["messages_per_24h"] = messages
      flags["unlimited_messages"] = messages.nil?
      # Configurações › Mensagens do Free mostra o mesmo número (lido do plano)
      AppConfig.update_app_settings!("free_messages_per_day" => messages) if plan.free? && messages
    end

    (incoming["features"] || {}).each do |key, value|
      next unless FEATURES.key?(key)

      on = ActiveModel::Type::Boolean.new.cast(value) == true
      next if key == "reply_prompts" && plan.gold? # Gold sempre responde (Plan#allows_reply_prompts?)

      flags[key] = on
      if key == "invisible_mode"
        flags["allow_invisible"] = on
        attrs[:has_incognito] = on
      end
    end

    plan.assign_attributes(attrs.merge(features: flags))
    after = snapshot(plan)
    kept = worse_rules(plan, before, after)
    if kept.any?
      previous = flags["grandfathered"].is_a?(Hash) ? flags["grandfathered"] : {}
      values = (previous["values"] || {}).merge(kept) { |_k, old, _new| old } # guarda o valor mais antigo
      flags["grandfathered"] = { "since" => Time.current.iso8601, "values" => values }
      plan.features = flags
    end

    plan.save!
    changes = diff(before, after)
    AdminLog.create!(admin_id: admin.id, action: "plan_rules_updated", target_type: "Plan", target_id: plan.id,
                     details: { plano: plan.name, mudancas: changes, mantido_ate_renovar: kept })
    PlanChangeNoticeJob.perform_later(plan.id, kept.keys) if kept.any?
    Result.new(ok: true, changes: changes, kept: kept)
  end

  # O que piorou para quem paga: { "messages_limit" => nil (era sem limite), ... }
  def worse_rules(plan, before, after)
    return {} if plan.free? || !plan.users.where("premium_until > ?", Time.current).exists?

    kept = {}
    %w[likes_limit messages_limit].each do |rule|
      old, new = before[rule], after[rule]
      kept[rule] = old if !new.nil? && (old.nil? || new < old)
    end
    kept["allows_invisible?"] = true if before["features"]["invisible_mode"] && !after["features"]["invisible_mode"]
    kept
  end

  def diff(before, after)
    out = {}
    %w[price_cents likes_limit messages_limit].each { |k| out[k] = [ before[k], after[k] ] if before[k] != after[k] }
    before["features"].each { |k, v| out[k] = [ v, after["features"][k] ] if v != after["features"][k] }
    out
  end
end
