# app/services/advanced_discovery_service.rb
class AdvancedDiscoveryService
  def initialize(user)
    @user = user
  end

  # Distâncias tentadas com "Ampliar se acabarem os perfis" (km), depois da escolhida
  EXPAND_STEPS_KM = [ 50, 150, 500, 2_000 ].freeze

  # Quem está mais perto aparece primeiro: até 300 m, 2 km, 10 km e 50 km. Dentro de cada
  # faixa continuam o sorteio e a preferência por interesses em comum. Depois disso, a
  # ordem de antes (mesma cidade, mesmo estado, o resto). 2/10/50 km são ajustáveis.
  DISTANCE_BANDS_KM = [ 0.3, 2, 10, 50 ].freeze

  # filters (a tela de início manda LeadFilters#to_discovery):
  #   distance (km), min_age/max_age, expand (amplia a distância se ninguém aparecer),
  #   genders (valores de users.gender, minúsculos; [] = todos; sem a chave = "Quero
  #   conhecer" do perfil), interest_terms (pelo menos um nos interesses),
  #   online, verified, with_bio
  def find_next_eligible_user(excluded_user_ids, filters = {})
    distance = filters[:distance].to_i > 0 ? filters[:distance].to_i : 500
    distances = [ distance ]
    distances += EXPAND_STEPS_KM.select { |km| km > distance } if filters[:expand]

    distances.each do |km|
      user, dist = find_within(excluded_user_ids, filters, km)
      return user, dist if user
    end
    return nil, nil
  end

  private

  def find_within(excluded_user_ids, filters, search_distance)
    min_age = filters[:min_age]
    max_age = filters[:max_age]

    # 1. Constrói a query base: Localização (Dinâmica) e Exclusão
    # Usamos search_distance aqui em vez do 10 fixo
    # User.visible: regra de discovery — usuários em modo invisível não aparecem
    base_query = User.visible
                     .near([@user.latitude, @user.longitude], search_distance)
                     .where.not(id: @user.id)
                     .where.not(id: excluded_user_ids)

    # 2. Aplica Filtro de Idade (NOVO)
    if min_age.present? && max_age.present?
      base_query = base_query.filter_by_age(min_age, max_age)
    end

    # 3. Gênero: o filtro "Quero conhecer" da tela de início, ou o do perfil
    if filters.key?(:genders)
      base_query = base_query.where("LOWER(users.gender) IN (?)", filters[:genders]) if filters[:genders].present?
    else
      interested_in = @user.interested_in
      generic_options = ["Outro", "Não-binário", "Prefiro não dizer", "Mulher", "Homem"]
      if interested_in.present? && !generic_options.include?(interested_in)
        base_query = base_query.where(gender: interested_in)
      end
    end

    # Mais filtros
    base_query = base_query.where("users.last_seen_at > ?", User::ONLINE_WINDOW.ago) if filters[:online]
    base_query = base_query.where(verified: true) if filters[:verified]
    base_query = base_query.where.not(bio: [ nil, "" ]) if filters[:with_bio]

    # 4. Carrega para memória
    base_users = base_query.to_a

    # Interesses em comum: pelo menos um dos escolhidos nos interesses do perfil
    if filters[:interest_terms].present?
      base_users = base_users.select { |u| shares_interest?(u, filters[:interest_terms]) }
    end

    return nil, nil if base_users.empty?

    # 5. Mais perto primeiro (faixas de distância), depois as camadas de antes:
    #    mesma cidade, outras cidades do mesmo estado, outros estados.
    # "Esgotar" acontece naturalmente: quem já recebeu oi ou foi pulado chega em
    # excluded_user_ids e sai do pool, fazendo a busca descer de faixa/camada.
    next_user = pick_by_distance(base_users)

    if next_user
      distance = Geocoder::Calculations.distance_between(
        [@user.latitude, @user.longitude],
        [next_user.latitude, next_user.longitude]
      ).round(1)
      return next_user, distance
    else
      return nil, nil
    end
  end

  # Interesses são texto livre ("Viagens", "Música ao vivo"…): compara sem acento e por trecho
  def shares_interest?(user, terms)
    hobbies = user.hobbies_list.map { |h| I18n.transliterate(h.to_s).downcase }
    hobbies.any? { |hobby| terms.any? { |term| hobby.include?(term) } }
  end

  # Faixas de distância, só com quem mandou a posição nas últimas 24 horas
  # (ConnectionPlace.fresh_position?): a posição de ontem não vale "menos de 300 m".
  # Quem não entra em nenhuma faixa segue a ordem por cidade/estado.
  def pick_by_distance(users)
    origin = [ @user.latitude, @user.longitude ]
    now    = Time.current
    fresh  = users.select { |u| ConnectionPlace.fresh_position?(u, now) }
    km_by_id = fresh.to_h do |u|
      [ u.id, Geocoder::Calculations.distance_between(origin, [ u.latitude, u.longitude ], units: :km) ]
    end

    DISTANCE_BANDS_KM.each do |km|
      chosen = pick_with_hobby_preference(fresh.select { |u| km_by_id[u.id] <= km })
      return chosen if chosen
    end

    pick_by_location_tier(users)
  end

  # Percorre as camadas de localização em ordem e sorteia dentro da primeira
  # camada que tiver candidatos. Usuário sem cidade/estado cadastrado cai
  # direto na camada geral (comportamento anterior).
  def pick_by_location_tier(users)
    city  = @user.city.to_s.strip
    state = @user.state.to_s.strip

    tiers = []
    tiers << ->(u) { same_text?(u.city, city) && same_text?(u.state, state) } if city.present? && state.present?
    tiers << ->(u) { same_text?(u.state, state) }                             if state.present?
    tiers << ->(_) { true }

    tiers.each do |tier|
      candidates = users.select(&tier)
      chosen = pick_with_hobby_preference(candidates)
      return chosen if chosen
    end

    nil
  end

  # Dentro da camada, mantém a preferência existente: quem tem hobbies em comum
  # vem primeiro; sem ninguém em comum, qualquer um da camada serve.
  def pick_with_hobby_preference(candidates)
    return nil if candidates.empty?

    user_hobbies = @user.hobbies_list
    if user_hobbies.any?
      with_common = candidates.select { |u| (u.hobbies_list & user_hobbies).any? }
      return with_common.sample if with_common.any?
    end

    candidates.sample
  end

  # Comparação tolerante: ignora maiúsculas/minúsculas e espaços nas pontas
  # (Geocoder pode gravar "Itabuna" / "itabuna " dependendo da fonte).
  def same_text?(a, b)
    a.to_s.strip.casecmp?(b.to_s.strip)
  end
end
