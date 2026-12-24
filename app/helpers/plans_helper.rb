module PlansHelper
  # Lista de recursos dos cards de /plans (rótulo do mockup => chave em plans.features).
  # :soon = recurso que ainda não existe: aparece como "Em breve" e conta só no Gold.
  # :hide_age = Plan#allows_hide_age? (chave hide_age de features ou, sem ela, o Gold).
  PLANS_PAGE_PERKS = [
    [ "Interação ilimitada no mapa", "likes_right_unlimited" ],
    [ "Ver quem curtiu você",        "see_who_liked_me" ],
    [ "Ver quem você curtiu",        "see_who_i_liked" ],
    [ "Mensagens ilimitadas",        "unlimited_messages" ],
    [ "Modo oculto",                 "allow_invisible" ],
    [ "Esconder minha idade",        :hide_age ],
    [ "Explorar outras cidades",     "search_by_distance" ],
    [ "Voltar perfil não curtido",   "rewind_profile" ]
  ].freeze

  # Card do Plus na página inicial (item 3 dos ajustes do site): rótulo => chave em
  # plans.features. Só aparecem as que o plano tem no banco. "Mensagens ilimitadas" fica
  # de fora de propósito: User#can_send_message? libera o Plus, mas o anúncio depende de
  # decisão de negócio — até lá, o site não promete mensagens ilimitadas no Plus.
  LANDING_PLUS_PERKS = [
    [ "Interação ilimitada no mapa", "likes_right_unlimited" ],
    [ "Veja quem curtiu você",       "see_who_liked_me" ],
    [ "Veja quem você curtiu",       "see_who_i_liked" ]
  ].freeze

  def landing_plus_perks(plan)
    LANDING_PLUS_PERKS.select { |_label, key| plan_page_perk?(plan, key) }.map(&:first)
  end

  # Frase de cada card; plano novo sem frase aqui usa plans.description
  PLAN_TAGLINES = {
    "gold" => "Tudo liberado. Veja sem ser visto e fale com quem quiser.",
    "plus" => "Descubra quem curtiu você e aproveite o mapa sem limites.",
    "free" => "Para começar: apareça no mapa e converse com quem está perto."
  }.freeze

  # Cores do card: gold / plus / free; outro plano pago usa as do Plus
  def plan_theme(plan)
    return plan.code if %w[gold plus free].include?(plan.code)

    plan.price_cents.to_i.zero? ? "free" : "plus"
  end

  def plan_tagline(plan)
    PLAN_TAGLINES[plan.code] || plan.description
  end

  # "R$ 47,99" / "R$ 0"
  # "R$ 29,90" a partir de centavos (botão "Pagar com o saldo", plans/_wallet_option)
  def plan_money(cents)
    number_to_currency(cents.to_i / 100.0, unit: "R$", separator: ",", delimiter: ".", format: "%u %n")
  end

  def plan_price_label(plan)
    cents = plan.price_cents.to_i
    return "R$ 0" if cents.zero?

    number_to_currency(cents / 100.0, unit: "R$ ", separator: ",", delimiter: ".", format: "%u%n")
  end

  # Mensagens no Plus: User#can_send_message? libera sem limite, mas o card dizia "não
  # incluído". Até a decisão de negócio, o card do Plus não fala de mensagens.
  PERKS_PENDING_DECISION = { "plus" => %w[unlimited_messages] }.freeze

  def plans_page_perks_for(plan)
    pending = PERKS_PENDING_DECISION.fetch(plan.code, [])
    PLANS_PAGE_PERKS.reject { |_label, key| pending.include?(key) }
  end

  def plan_page_perk?(plan, key)
    return plan.code == "gold" if key == :soon
    return plan.allows_hide_age? if key == :hide_age

    (plan.features || {})[key] == true
  end

  # Botão do rodapé do card: [:texto, rótulo] (contorno, sem ação) ou [:checkout, rótulo]
  # :subscribe — "Assinar" (assinatura mensal no cartão, SubscriptionsController); o
  # pagamento de 1 mês só (Pix/débito, CheckoutController) aparece como opção embaixo
  def plan_page_cta(plan, user)
    current_plan = user&.plan

    if current_plan && plan.id == current_plan.id
      renewal = user.subscriptions.authorized.find_by(plan: plan)&.next_payment_date
      if renewal && !plan.price_cents.to_i.zero?
        [ :text, "Assinatura ativa · renova em #{renewal.strftime('%d/%m/%Y')}" ]
      elsif user.premium_until.present? && user.premium_until.future? && !plan.price_cents.to_i.zero?
        [ :text, "Ativo até #{user.premium_until.strftime('%d/%m/%Y')}" ]
      else
        [ :text, "Seu plano atual" ]
      end
    elsif plan.price_cents.to_i.zero?
      [ :text, "Plano gratuito" ]
    elsif current_plan && plan.price_cents.to_i < current_plan.price_cents.to_i
      [ :text, "Incluído no seu plano" ]
    else
      [ :subscribe, "Assinar #{plan.name}" ]
    end
  end
end
