class UsersController < ApplicationController
  include MapBroadcasting

  before_action :authenticate_user!

  # update_location aceita dois caminhos de autenticação:
  #   1. Bearer JWT  — app nativo iOS em background (sem WKWebView ativo, sem CSRF)
  #   2. Sessão web  — navegador / PWA (Devise session + CSRF normal)
  skip_before_action :verify_authenticity_token, only: [:update_location]
  skip_before_action :authenticate_user!,        only: [:update_location]
  before_action      :authenticate_for_location!, only: [:update_location]
  
  # ==========================================
  #  AÇÕES DE SEGURANÇA E INTERAÇÃO
  # ==========================================

  # Ação para bloquear usuário (Via POST)
  def block
    @user_to_block = User.find(params[:id])

    current_user.blocks_sent.create!(blocked: @user_to_block)

    Match.where(user: current_user, matched_user: @user_to_block)
         .or(Match.where(user: @user_to_block, matched_user: current_user))
         .destroy_all

    Like.where(liker: current_user, liked: @user_to_block).destroy_all
    Like.where(liker: @user_to_block, liked: current_user).destroy_all

    respond_to do |format|
      format.html { redirect_to lead_path, notice: "Usuário bloqueado." }
      format.json { head :ok }
    end
  rescue ActiveRecord::RecordInvalid
    respond_to do |format|
      format.html { redirect_to lead_path, alert: "Erro ao bloquear usuário." }
      format.json { head :unprocessable_entity }
    end
  end

  # Ação para desbloquear usuário (Via DELETE /users/:id/unblock)
  def unblock
    @user_to_unblock = User.find(params[:id])
    current_user.blocks_sent.find_by(blocked: @user_to_unblock)&.destroy
    redirect_to safety_history_path, notice: "#{@user_to_unblock.display_name} foi desbloqueado."
  end

  # Histórico: bloqueados + denúncias enviadas
  def safety_history
    @blocked_users = current_user.blocked_users.includes(:avatar_attachment, album_photos_attachments: :blob)
    @my_reports    = current_user.reports_sent.with_attached_photos.order(created_at: :desc)
    @my_reports    = @my_reports.includes(:reported_user) if Report.reported_user_column?
    respond_to do |format|
      format.html
    end
  end

 # Ação para o botão de "Modo Invisível" no Mapa
  # POST /users/toggle_visibility — modo oculto do mapa (Gold).
  # Params opcionais: invisible (estado desejado; sem ele, inverte) e latitude/longitude
  # (posição atual, para reaparecer já no lugar certo).
  #
  # Tem que ser imediato:
  #   - update_columns: só grava a coluna. O update completo rodava validações e
  #     callbacks — entre eles o geocode do endereço (Nominatim, até 5 s de espera) —
  #     e a resposta (e o "sumir" para os outros) só saía depois disso;
  #   - ao ficar visível, avisa na hora quem está por perto (antes ninguém era avisado:
  #     a pessoa só reaparecia para os outros quando andasse 5 m e o celular mandasse
  #     uma posição nova);
  #   - ao ficar oculto, o "leave" tira o marcador do mapa dos outros na hora.
  def toggle_visibility
    unless current_user.can_use_invisible_mode?
      # 403 com a flag para o JS abrir o aviso do Gold
      return render json: { upgrade_required: true, plan: "Gold" }, status: :forbidden
    end

    invisible = params.key?(:invisible) ? ActiveModel::Type::Boolean.new.cast(params[:invisible]) : !current_user.invisible
    now = Time.current
    attrs = { invisible: invisible, updated_at: now }

    lat = params[:latitude].to_f
    lng = params[:longitude].to_f
    if !invisible && !(lat.zero? && lng.zero?)
      attrs.merge!(latitude: lat, longitude: lng, last_seen_at: now, last_location_updated_at: now)
    end

    current_user.update_columns(attrs)

    if invisible
      broadcast_map_leave(current_user)
    elsif current_user.latitude.present? && current_user.longitude.present?
      broadcast_map_presence(current_user, current_user.latitude, current_user.longitude)
    end

    render json: { invisible: invisible, message: "Visibilidade alterada" }, status: :ok
  end

  def update_location
    user = @location_user
    return head :ok if user.hidden_from_map? # oculto ou localização desligada: não grava

    lat = params[:latitude].to_f
    lng = params[:longitude].to_f

    return head :unprocessable_entity if lat.zero? && lng.zero?

    # update_columns ignora callbacks (geocoder, validações) — fundamental para
    # que este endpoint de heartbeat responda rapidamente sem efeitos colaterais.
    user.update_columns(
      latitude: lat,
      longitude: lng,
      last_seen_at: Time.zone.now,
      last_location_updated_at: Time.zone.now
    )
    broadcast_map_presence(user, lat, lng)
    head :ok
  end

  # ==========================================
  #  VIEWS PRINCIPAIS
  # ==========================================

  
  
  def discover_3d
  # Esta ação renderizará a view app/views/users/discover-3d.html.erb
  end


  # ?context=map: o mapa (/discover_3d, map_3d.js) busca só o perfil, sem layout, e
  # abre na folha do perfil completo (users/_full_profile com in_map).
  def show
    @user = User.with_attached_avatar.with_attached_album_photos.find(params[:id])
    in_map = params[:context] == "map"

    # SEGURANÇA: Verifica bloqueios antes de mostrar o perfil
    if current_user.excluded_user_ids.include?(@user.id)
      return head(:not_found) if in_map

      redirect_to discover_3d_path, alert: "Perfil indisponível."
      return
    end

    # MODO INVISÍVEL (navegação 100% oculta): perfil de usuário invisível fica
    # inacessível para todos — some da galeria, do mapa e também da tela de perfil.
    # O próprio usuário continua vendo o seu perfil normalmente.
    # Conta congelada: mesma regra — ninguém vê o perfil enquanto estiver congelada.
    if (@user.invisible? || @user.account_frozen?) && @user.id != current_user.id
      return head(:not_found) if in_map

      redirect_to discover_3d_path, alert: "Perfil indisponível."
      return
    end

    # Botão de oi já marcado (oi que ainda vale) e estrela de favorito no estado certo
    @liked       = current_user.likes.active.where(liked_id: @user.id).exists?
    @favorite_id = current_user.favorites.where(favorited_user_id: @user.id).pick(:id)
    # Conversa que já existe (match por curtida ou começada pelo "Mensagem"): o
    # "Mandar mensagem" do perfil abre direto, sem passar pelo start_chat
    @match_with = Match.for_user(current_user.id)
                       .where("user_id = :id OR matched_user_id = :id", id: @user.id).first

    if in_map
      like_record = current_user.likes.active.find_by(liked_id: @user.id)
      render partial: "users/full_profile",
             locals: { user: @user, liked: @liked, favorite_id: @favorite_id, in_map: true, like_record: like_record }
    end

  rescue ActiveRecord::RecordNotFound
    return head(:not_found) if params[:context] == "map"

    redirect_to discover_3d_path, alert: "Usuário não encontrado."
  end

  def me_profile
    @user = current_user
    @user.album_photos.load
    # Carrossel "Planos" (do mais barato ao mais caro)
    @plans = Plan.active.order(:price_cents)
  end

  # Privacidade e localização (aberta por Meu Perfil): resumo, controles e a
  # política em tópicos. A política completa continua pública em /politica-de-privacidade.
  def privacy_settings
    @user = current_user
  end

  # "Localização em tempo real" — vale para todos os planos. Desligar tira a pessoa
  # do mapa na hora e para de gravar a posição (update_location / nearby).
  def toggle_share_location
    sharing = !current_user.sharing_location?
    current_user.set_share_location!(sharing)
    # A autorização de segundo plano fica guardada: desligada, a localização já não é usada
    # (User#hidden_from_map?), e ao religar volta como a pessoa tinha escolhido.
    broadcast_map_leave(current_user) unless sharing
    render json: { share_location: sharing, location_consent: current_user.location_consent_state }
  end

  # Tela de autorização do mapa (antes do pedido do sistema). choice:
  #   background — "Autorizar em segundo plano" (grava UserConsent background_location)
  #   foreground — "Só com o app aberto"
  #   none       — "Agora não" (some do mapa e apaga a posição)
  # Sem a tabela user_consents (migration não aplicada) não há como registrar o
  # segundo plano: vale como "só com o app aberto".
  def location_consent
    source  = params[:source].to_s == "signup" ? "signup_map" : "map_prompt"
    context = { ip: request.remote_ip, user_agent: request.user_agent, source: source }

    case params[:choice].to_s
    when "allow"
      # Etapa Mapa do cadastro: liga com o app aberto e deixa o segundo plano para depois
      # (nada é gravado sobre ele — o mapa do app nativo ainda vai perguntar)
      current_user.set_share_location!(true)
    when "background", "in_use", "always"
      # Folha do Android: "Permitir durante o uso do app" (in_use) e "Permitir sempre"
      # (always). As duas seguem no mapa com o app minimizado; source guarda qual foi.
      context[:source] = "#{source}_#{params[:choice]}" unless params[:choice].to_s == "background"
      current_user.set_share_location!(true)
      current_user.record_consent!("background_location", granted: true, context: context, version: nil) if UserConsent.available?
    when "foreground"
      current_user.set_share_location!(true)
      # Registra a recusa do segundo plano (se já não estiver registrada)
      if UserConsent.available? && current_user.latest_consents["background_location"]&.granted != false
        current_user.record_consent!("background_location", granted: false, context: context, version: nil)
      end
    when "off"
      # Botão da seta no mapa: some e apaga a posição, mas guarda a autorização de
      # segundo plano para quando religar
      current_user.set_share_location!(false)
      broadcast_map_leave(current_user)
    when "none"
      current_user.set_share_location!(false)
      withdraw_background_location!("map_prompt")
      broadcast_map_leave(current_user)
    else
      return render(json: { error: "Escolha inválida" }, status: :unprocessable_entity)
    end

    render json: { location_consent: current_user.location_consent_state }
  end

  # =========================================================
  # CONGELAR CONTA (ver User#freeze_account!)
  # "Vou congelar" (folha Encerrar conta) → tela "Até breve!" (/conta/congelada):
  #   "Entendi" sai da conta; "Mudei de ideia, descongelar agora" volta a Meu Perfil.
  # Depois disso, congelada e logada (entrou de novo ou reabriu o app), qualquer
  # página leva a "Que bom que você voltou" (/conta/de-volta,
  # ApplicationController#redirect_frozen_account!): "Descongelar conta" ou
  # "Agora não, sair" — as mesmas ações das duas telas.
  # =========================================================

  def freeze_account
    return redirect_to(my_profile_path, alert: "Não deu para congelar agora. Tente de novo.") unless User.account_freezing?

    current_user.freeze_account!
    broadcast_map_leave(current_user)
    redirect_to account_frozen_path
  end

  def account_frozen
    return redirect_to(my_profile_path) unless current_user.account_frozen?

    @hide_sidebar = true
  end

  def account_frozen_return
    return redirect_to(my_profile_path) unless current_user.account_frozen?

    @hide_sidebar = true
    @first_name   = current_user.display_name.to_s.split.first
    flash.delete(:notice) # o "Login realizado com sucesso." não cabe nesta tela
  end

  # "Entendi" / "Agora não, sair": sai da conta, que continua congelada
  def leave_frozen_account
    sign_out current_user
    redirect_to new_user_session_path, notice: "Sua conta está congelada. Quando quiser voltar, é só entrar de novo."
  end

  # "Mudei de ideia, descongelar agora" / "Descongelar conta": volta a aparecer e cai
  # em Meu Perfil com o aviso "Que bom que você ficou!" (shared/_unfreeze_toast.html.erb)
  def unfreeze_account
    if current_user.account_frozen?
      current_user.unfreeze_account!
      flash[:account_unfrozen] = true
    end
    redirect_to my_profile_path
  end

  # "Esconder minha idade" — Gold (Plan#allows_hide_age?)
  def toggle_hide_age
    unless current_user.can_hide_age?
      return render json: { upgrade_required: true, plan: "Gold" }, status: :forbidden
    end
    unless User.age_hiding?
      return render json: { error: "Recurso indisponível no momento." }, status: :service_unavailable
    end

    hidden = !current_user.age_hidden?
    current_user.update_column(:hide_age, hidden)
    render json: { hide_age: hidden }
  end

  # POST /privacidade/anuncios — "Não ver anúncios" do cartão "Seu plano" (Gold).
  # Fora do Gold: 403 e o privacy_toggle_controller abre o modal (type=ads).
  def toggle_hide_ads
    unless current_user.can_hide_ads?
      return render json: { upgrade_required: true, plan: "Gold" }, status: :forbidden
    end
    unless User.ads_hiding?
      return render json: { error: "Recurso indisponível no momento." }, status: :service_unavailable
    end

    hidden = !current_user.ads_hidden?
    current_user.update_column(:hide_ads, hidden)
    render json: { hide_ads: hidden }
  end

  def safety_center
    respond_to do |format|
      format.html
    end
  end

  # Mesma tela de Editar Perfil, abrindo na aba "Pré-visualizar"
  def preview
    @user = current_user
    @tab  = "preview"
    render :edit
  end

  # ==========================================
  #  ACTION LEAD (SWIPE / TINDER)
  # ==========================================
  def lead
    # Filtros: "Aplicar filtros" (f[...]) e "Limpar" (limpar_filtros) gravam na sessão e
    # voltam para /lead limpo — assim valem também depois de curtir ou rejeitar
    if params[:limpar_filtros].present?
      session.delete(LeadFilters::SESSION_KEY)
      return redirect_to(lead_path)
    elsif params[:f].present?
      session[LeadFilters::SESSION_KEY] = LeadFilters.from_params(params[:f], current_user).to_session
      return redirect_to(lead_path)
    end

    # 0. SEM POSIÇÃO: em desenvolvimento usa uma posição fixa (seed em Itabuna/BA); fora
    #    dele, nunca inventa a posição de ninguém — a tela pede para ativar a localização
    if current_user.latitude.nil? || current_user.longitude.nil?
      if Rails.env.development?
        current_user.update(latitude: -14.7876, longitude: -39.2781)
      else
        @missing_location = true
      end
    end

    # 1. POPUP DE MATCH (Se acabou de dar match)
    if params[:match] == "true" && params[:match_id].present?
      @match = Match.find(params[:match_id])

      if @match.user_id == current_user.id || @match.matched_user_id == current_user.id
        @next_user = @match.other_user(current_user)
        # return (Removido return para não quebrar o resto da página se houver match)
        # Idealmente, o modal aparece SOBRE a tela normal. 
      end
    end

    # 2. FILTROS (folha "Filtros" — LeadFilters)
    @lead_filters = lead_filters

    # 3. BUSCA — ignora quem eu pulei, a quem dei um oi que ainda vale, conexões e
    #    bloqueios (User#discovery_ignored_ids). Oi vencido deixa o perfil voltar.
    ignored_ids = current_user.discovery_ignored_ids

    return if @missing_location

    @next_user, @distance = AdvancedDiscoveryService.new(current_user)
                                      .find_next_eligible_user(ignored_ids, @lead_filters.to_discovery)
    # Anúncio no lugar desta pessoa (AdSlot: 1 a cada 13 passadas, até 3 a cada 5 h).
    # Sem pessoa para mostrar depois, não entra anúncio.
    @ad = AdSlot.home_ad_for(current_user) if @next_user
  end

  # ==========================================
  #  API DO MAPA (NEARBY) -- CORRIGIDA --
  # ==========================================
  def nearby
    latitude = params[:latitude].to_f
    longitude = params[:longitude].to_f

    # Verifica coordenadas ANTES de qualquer gravação.
    # Se o GPS enviar (0,0) (bug ou aquecimento pós-desbloqueio), não corrompemos
    # as coordenadas do utilizador na BD e não o fazemos desaparecer do mapa de outros.
    if latitude.zero? && longitude.zero?
      render json: [], status: :ok
      return
    end

    # Mínimo de 150m independente do slider: GPS de celular tem erro de 20-80m por
    # dispositivo — sem esse piso, raios curtos excluem usuários fisicamente próximos.
    # Máximo de 300 m ("Só quem está perto te vê"), seja qual for o parâmetro.
    raw_range_km = params[:range].present? ? (params[:range].to_f / 1000.0) : User::MAP_RADIUS_KM
    range_km = raw_range_km.clamp(0.15, User::MAP_RADIUS_KM)
    gender_filter = params[:gender]&.downcase

    # Oculto ou com a localização desligada: a posição não é gravada nem enviada
    unless current_user.hidden_from_map?
      current_user.update_columns(
        latitude: latitude,
        longitude: longitude,
        last_seen_at: Time.current,
        last_location_updated_at: Time.current
      )
      broadcast_map_presence(current_user, latitude, longitude)
    end

    # Busca a partir do GPS deste pedido (quem está oculto não tem posição no banco).
    # O Service já tira ocultos, quem desligou a localização e passa a posição aproximada.
    blocked_ids = current_user.excluded_user_ids
    users_data  = DiscoveryService.new(current_user)
                                  .find_nearby_users(range_km, gender_filter, origin: [ latitude, longitude ])
                                  .reject { |u| blocked_ids.include?(u[:id]) }

    # Online = User::ONLINE_WINDOW (o mesmo significado no app todo)
    final_json = users_data.map do |u|
      u.merge(online: u[:last_seen_at].present? && u[:last_seen_at] > User::ONLINE_WINDOW.ago)
    end

    render json: final_json
  rescue => e
    Rails.logger.error "Erro em /users/nearby: #{e.message}"
    render json: { error: "Erro interno", details: e.message }, status: :internal_server_error
  end

  # ==========================================
  #  EDIÇÃO DE PERFIL
  # ==========================================
  def edit
    @user = current_user
    @tab  = "edit"
  end

  def update
    @user = current_user

    # 1. Removemos album_photos dos parâmetros de atualização em massa
    # para evitar que o Rails tente sobrescrever as fotos que já existem
    user_update_params = user_params.except(:album_photos)
    # Profissão: "Não achou? Escreva aqui" vale mais que o chip escolhido
    other = params.dig(:user, :occupation_other).to_s.squish
    user_update_params[:occupation] = other if other.present? && User.profile_details?

    # 2. Nova ordem do álbum (segurar e arrastar) — antes das fotos novas,
    # que sempre entram no fim
    album_order = album_order_param
    @user.reorder_album_photos!(album_order) if album_order.present?

    # 3. Fotos novas, até completar as 6 posições (a principal + 5 no álbum)
    new_photos = Array(params[:user][:album_photos]).compact_blank
    if new_photos.any?
      free_slots = User.album_photos_limit - @user.album_photos.count
      # Filtro de fotos (PhotoGate): só entram no álbum as liberadas
      held = []
      new_photos.first([ free_slots, 0 ].max).each do |photo|
        admission = PhotoGate.admit(user: @user, kind: "album", file: photo)
        admission.pass? ? @user.album_photos.attach(admission.attachable) : held << admission.message
      end
      flash[:alert] = held.uniq.join(" ") if held.any?
      flash[:alert] = "Você pode ter até 6 fotos. Remova uma para adicionar outra." if new_photos.size > free_slots
    end

    # Perguntas do perfil (seção "Perguntas" do Editar perfil)
    if params[:profile_prompts_submitted].present? && ProfilePrompt.available?
      rows = params.fetch(:profile_prompts, {}).permit!.to_h.values
      ProfilePrompt.sync!(@user, rows)
    end

    # "Quem quero conhecer": exige a autorização (ou "Prefiro não informar")
    if user_update_params.key?(:interested_in)
      choice_error = @user.assign_interested_in_choice(
        user_update_params.delete(:interested_in), consent: params.dig(:user, :interested_in_consent),
        show: params.dig(:user, :show_interested_in)
      )
      if choice_error
        @user.assign_attributes(user_update_params)
        @user.errors.add(:base, choice_error)
        @tab = "edit"
        return render(:edit, status: :unprocessable_entity)
      end
    end

    if @user.update(user_update_params)
      @user.record_interested_in_consent!(interested_in_consent_context)
      # Volta para a aba em que a pessoa tocou "Salvar" (Editar ou Pré-visualizar)
      back_to = params[:return_tab] == "preview" ? preview_profile_path : edit_profile_path
      flash[:profile_saved] = true # aviso "Perfil atualizado" (shared/_profile_saved_toast)
      redirect_to back_to, status: :see_other
    else
      @tab = "edit"
      render :edit, status: :unprocessable_entity
    end
  end

  def upload_avatar
    @user = current_user
    file  = params.dig(:user, :avatar_original) || params[:avatar_original]

    unless file.present?
      redirect_to edit_profile_path, alert: "Nenhuma imagem foi recebida. Tente novamente.", status: :see_other
      return
    end

    @user.avatar_original.attach(file)
    redirect_to crop_avatar_profile_path, status: :see_other
  end

  def crop_avatar
    @user = current_user
    unless @user.avatar_original.attached?
      redirect_to edit_profile_path
    end
  end

  # Tempo para o "Desfazer" do aviso "Foto atualizada" (a foto anterior fica guardada)
  AVATAR_UNDO_WINDOW = 10.minutes

  def apply_crop
    @user = current_user
    file  = params[:avatar]
    unless file
      render json: { error: "arquivo ausente" }, status: :unprocessable_entity
      return
    end

    # Filtro de fotos (PhotoGate, item 11 do painel): em análise ou barrada, a foto
    # atual continua e a pessoa lê o aviso ao recarregar
    admission = PhotoGate.admit(user: @user, kind: "avatar", file: file)
    unless admission.pass?
      flash[:alert] = admission.message
      return render json: { ok: true, held: true, message: admission.message }
    end

    # A anterior sai do perfil mas o arquivo fica guardado (detach não apaga) para o Desfazer.
    # O id fica na sessão (no servidor): o Desfazer só devolve a SUA foto anterior.
    previous = @user.avatar.attached? ? @user.avatar.blob : nil
    @user.avatar.detach if previous
    @user.avatar.attach(admission.attachable)

    if previous
      session[:avatar_undo] = { "blob_id" => previous.id, "until" => AVATAR_UNDO_WINDOW.from_now.to_i }
      AvatarUndoCleanupJob.set(wait: AVATAR_UNDO_WINDOW).perform_later(previous.id)
      flash[:avatar_changed] = "undo"
    else
      flash[:avatar_changed] = "first"
    end
    render json: { ok: true }
  end

  # POST /profile/undo_avatar — "Desfazer" do aviso "Foto atualizada": volta a foto anterior
  def undo_avatar
    undo = session.delete(:avatar_undo) || {}
    blob = ActiveStorage::Blob.find_by(id: undo["blob_id"]) if undo["until"].to_i > Time.current.to_i

    if blob
      replaced = current_user.avatar.attached? ? current_user.avatar.blob : nil
      current_user.avatar.detach if replaced
      current_user.avatar.attach(blob)
      replaced&.purge_later if replaced && replaced.id != blob.id
      flash[:avatar_changed] = "restored"
    else
      flash[:alert] = "Não dá mais para desfazer a troca da foto."
    end
    redirect_to edit_profile_path, status: :see_other
  end

  LOST_CONNECTION_MESSAGE = "Essa pessoa tinha te dado um oi. Vocês teriam se conectado 💔".freeze

  def reject
    target_user = User.find_by(id: params[:user_id])

    # A pessoa pulada tinha dado um oi que ainda valia: vocês teriam se conectado
    lost_match = target_user &&
                 Like.active.where(liker_id: target_user.id, liked_id: current_user.id).exists?

    # "Pular" (recusa). Se já havia um oi meu vencido para essa pessoa, ele vira a recusa.
    existing = current_user.likes.find_by(liked_id: params[:user_id])
    if existing
      existing.update(is_like: false, **(existing.has_attribute?(:expires_at) ? { expires_at: nil } : {}))
    else
      current_user.likes.create(liked_id: params[:user_id], is_like: false)
    end
    # Pessoa passada no Início: conta para o anúncio (AdSlot — 1 a cada 13)
    AdSlot.record_swipe!(current_user) unless %w[map profile].include?(params[:source])

    # Mapa e perfil (/users/:id) chamam via fetch e cuidam da navegação no JS
    if %w[map profile].include?(params[:source])
      return head :ok
    end

    respond_to do |format|
      format.turbo_stream do
        ignored_ids  = current_user.discovery_ignored_ids
        @next_user, @distance = AdvancedDiscoveryService.new(current_user)
                                  .find_next_eligible_user(ignored_ids, lead_filters.to_discovery)

        streams = []
        if lost_match
          streams << turbo_stream.prepend("toast-container",
            partial: "shared/toast",
            locals: { message: LOST_CONNECTION_MESSAGE, type: "alert" })
        end
        streams << turbo_stream.update("swipe-area",
          partial: "users/swipe_area",
          locals: { next_user: @next_user, distance: @distance, ad: (AdSlot.home_ad_for(current_user) if @next_user) })

        render turbo_stream: streams
      end
      format.html do
        flash[:alert] = LOST_CONNECTION_MESSAGE if lost_match
        redirect_to lead_path
      end
    end

  rescue ActiveRecord::RecordNotFound
    if %w[map profile].include?(params[:source])
      head :not_found
    else
      redirect_to lead_path
    end
  end

  # "Voltar" ao perfil pulado: só Gold (User#can_rewind? — cupom também libera). Quem não
  # tem abre o painel de planos.
  def rewind
    unless current_user.can_rewind?
      return respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.update("upgrade-modal-container",
                                                   partial: "shared/upgrade_modal", locals: { type: "rewind" })
        end
        format.json { render json: { status: "upgrade_required" }, status: :forbidden }
        format.html { redirect_to plans_path, alert: "Voltar ao perfil anterior é do plano Gold." }
      end
    end

    last_reject = current_user.likes
                               .where(is_like: false)
                               .order(created_at: :desc)
                               .first

    unless last_reject
      respond_to do |format|
        format.turbo_stream {
          render turbo_stream: turbo_stream.update("rewind-flash",
            "<span class='rewind-empty-msg'>Nenhum perfil para voltar</span>")
        }
        format.html { redirect_to lead_path, alert: "Nenhum perfil para voltar." }
      end
      return
    end

    @next_user = User.find_by(id: last_reject.liked_id)
    last_reject.destroy

    @distance = if @next_user && current_user.latitude && current_user.longitude &&
                   @next_user.latitude && @next_user.longitude
      Geocoder::Calculations.distance_between(
        [current_user.latitude, current_user.longitude],
        [@next_user.latitude, @next_user.longitude],
        units: :km
      ).round(1)
    end

    respond_to do |format|
      format.turbo_stream {
        render turbo_stream: turbo_stream.update("swipe-area",
          partial: "users/swipe_area",
          locals: { next_user: @next_user, distance: @distance })
      }
      format.html { redirect_to lead_path }
    end
  end

  # Cadastro, etapa 2 de 3 — Perfil (users/onboarding). A etapa 1 (Conta) é a
  # devise/registrations/new; a 3 (Mapa) é onboarding_map.
  def onboarding
    redirect_to lead_path if current_user.onboarding_completed?
    @hide_sidebar = true
  end

  def complete_onboarding
    @hide_sidebar = true
    permitted = params.require(:user).permit(:gender, :interested_in, :birthdate, :phone, :zip_code, :street, :neighborhood, :city, :state)
    # Nascimento e celular vêm da etapa 1; aqui só completam contas antigas sem eles
    permitted.delete(:birthdate) if current_user.birthdate.present?
    permitted.delete(:phone) if current_user.phone.present?
    permitted[:phone] = normalize_br_phone(permitted[:phone]) if permitted.key?(:phone)

    @errors = []
    @errors << "Selecione seu gênero"                    if permitted[:gender].blank?
    @errors << "Selecione quem você quer conhecer"       if permitted[:interested_in].blank?
    @errors << "Data de nascimento é obrigatória"        if current_user.birthdate.nil? && permitted[:birthdate].blank?
    @errors << "Celular é obrigatório"                   if current_user.phone.blank? && permitted[:phone].blank?
    @errors << "Informe o CEP para localizarmos você"    if permitted[:zip_code].blank?

    # "Quem quero conhecer": exige a autorização (ou "Prefiro não informar")
    choice_error = current_user.assign_interested_in_choice(
      permitted[:interested_in], consent: params.dig(:user, :interested_in_consent),
      show: params.dig(:user, :show_interested_in)
    )
    @errors << choice_error if choice_error

    if @errors.any?
      render :onboarding, status: :unprocessable_entity
      return
    end

    current_user.assign_attributes(permitted.except(:interested_in))

    if current_user.save
      current_user.record_interested_in_consent!(interested_in_consent_context)
      # Promoções: caixa opcional e desmarcada da etapa 2 — grava a escolha, marcada ou não
      if UserConsent.available?
        current_user.record_consent!("marketing", granted: ActiveModel::Type::Boolean.new.cast(params.dig(:user, :marketing_opt_in)) || false,
                                     context: interested_in_consent_context, version: nil)
      end
      # update_column vai direto no banco, sem validações/callbacks
      # garante que onboarding_completed persiste mesmo que geocoder ou outra
      # callback interfira no save principal
      current_user.update_column(:onboarding_completed, true)

      # Aplica cupom, se fornecido (campo opcional do onboarding).
      # Falha no cupom não bloqueia o onboarding — apenas avisa via flash[:alert].
      flash[:notice] = "Perfil completado! Bem-vindo ao GeoMatch 🎉"
      if params[:user][:coupon_code].present?
        coupon_result = current_user.apply_coupon(params[:user][:coupon_code])
        if coupon_result[:success]
          flash[:notice] = "Perfil completado! #{coupon_result[:message]}"
        else
          flash[:alert] = coupon_result[:message]
        end
      end

      redirect_to onboarding_map_path
    else
      @errors = current_user.errors.full_messages
      render :onboarding, status: :unprocessable_entity
    end
  end

  # Cadastro, etapa 3 de 3 — Mapa: explica o uso da localização antes do pedido do
  # sistema. "Permitir" liga só com o app aberto (choice "allow"); o segundo plano é
  # outra autorização, que o mapa do app pergunta depois. Pular leva ao app igual.
  def onboarding_map
    return redirect_to(onboarding_path) unless current_user.onboarding_completed?

    @hide_sidebar = true
  end

  def verification
    # Se o usuário já enviou uma foto antes, podemos mostrar um aviso ou status
  end

  # Processa o envio dos documentos KYC (frente, verso e selfie)
  def send_verification
    front  = params[:document_front]
    back   = params[:document_back]
    selfie = params[:selfie_with_document]

    unless front.present? && back.present? && selfie.present?
      Rails.logger.error "[send_verification] Documentos incompletos para User##{current_user.id}. Recebidos: #{params.to_unsafe_h.keys}"
      flash.now[:alert] = "Por favor, envie as três fotos obrigatórias para continuar."
      render :verification and return
    end

    # Autorização obrigatória (LGPD): análise do documento e da selfie, inclusive pelo Google
    unless ActiveModel::Type::Boolean.new.cast(params[:identity_verification_consent])
      flash.now[:alert] = "Para enviar, marque a autorização de análise dos documentos."
      render :verification, status: :unprocessable_entity and return
    end

    # "Pedir revisão humana" (depois de uma recusa): vai direto para a equipe, sem a IA
    human_review = ActiveModel::Type::Boolean.new.cast(params[:human_review]) &&
                   current_user.ai_moderation_status == "rejected"
    previous = current_user.ai_moderation_details

    begin
      Rails.logger.info "[send_verification] Anexando documentos KYC para User##{current_user.id}"
      if UserConsent.available?
        current_user.record_consent!("identity_verification", granted: true, version: nil,
                                     context: { ip: request.remote_ip, user_agent: request.user_agent, source: "verification" })
      end
      current_user.document_front.attach(front)
      current_user.document_back.attach(back)
      current_user.selfie_with_document.attach(selfie)

      if human_review
        current_user.update_columns(
          ai_moderation_status:  "manual_review",
          ai_moderation_score:   nil,
          ai_moderation_details: { reason: "human_review_requested", previous_reason: (previous || {})["reason"] }
        )
        flash[:notice] = "Documentos enviados para revisão da nossa equipe."
      else
        current_user.update_columns(
          ai_moderation_status:  "pending",
          ai_moderation_score:   nil,
          ai_moderation_details: nil
        )
        AnalyzeVerificationPhotoJob.perform_later(current_user.id)
        flash[:notice] = "Documentos enviados com sucesso! Nossa equipe irá analisar seu KYC em breve."
      end
      redirect_to my_profile_path
    rescue => e
      Rails.logger.error "[send_verification] Erro ao anexar documentos para User##{current_user.id}: #{e.message}"
      flash[:alert] = "Erro ao salvar os documentos. Tente novamente."
      render :verification
    end
  end

  # Aplica um cupom a partir da tela de perfil (/meu-perfil)
  def apply_coupon
    coupon_code = params[:coupon_code].to_s.strip

    if coupon_code.present?
      coupon_result = current_user.apply_coupon(coupon_code)
      if coupon_result[:success]
        flash[:notice] = coupon_result[:message]
      else
        flash[:alert] = coupon_result[:message]
      end
    else
      flash[:alert] = "Por favor, insira um código de cupom."
    end

    redirect_to my_profile_path
  end

  # ==========================================
  #  PRIVATE
  # ==========================================
  private

  # Autenticação dual para POST /users/update_location.
  #
  # Caminho JWT (app nativo iOS em background):
  #   Header  → Authorization: Bearer <token>
  #   Token   → JWT gerado por JwtService, exposto via <meta name="api-token">
  #   CSRF    → não verificado (não há cookie de sessão em requests nativos)
  #
  # Caminho web (navegador / PWA):
  #   Auth    → Devise session (current_user)
  #   CSRF    → verificado manualmente (presence.js inclui X-CSRF-Token ou
  #              authenticity_token no corpo para sendBeacon)
  def authenticate_for_location!
    auth_header = request.headers['Authorization']

    if auth_header&.start_with?('Bearer ')
      token          = auth_header.split(' ', 2).last
      payload        = JwtService.decode(token)
      @location_user = User.find(payload[:sub])
    else
      verify_authenticity_token
      unless user_signed_in?
        head :unauthorized
        return
      end
      @location_user = current_user
    end
  rescue JWT::ExpiredSignature
    render json: { error: 'Token expirado' }, status: :unauthorized
  rescue JWT::DecodeError
    render json: { error: 'Token inválido' }, status: :unauthorized
  rescue ActiveRecord::RecordNotFound
    render json: { error: 'Usuário não encontrado' }, status: :unauthorized
  rescue ActionController::InvalidAuthenticityToken
    head :unprocessable_entity
  end

  # Filtros da tela de início guardados na sessão (padrões na primeira vez)
  def lead_filters
    LeadFilters.from_session(session, current_user)
  end

  # Celular digitado como "(71) 99999-9999": grava +55 com DDD e número, só dígitos
  # (o mesmo de Users::RegistrationsController#normalize_phone)
  def normalize_br_phone(phone)
    return phone if phone.blank?

    digits = phone.to_s.gsub(/\D/, "")
    digits = digits.delete_prefix("55") if digits.length > 11
    "+55#{digits}"
  end

  def interested_in_consent_context
    { ip: request.remote_ip, user_agent: request.user_agent, source: action_name }
  end

  # Localização desligada: o segundo plano deixa de estar autorizado (nova linha)
  def withdraw_background_location!(source)
    return unless UserConsent.available? && current_user.consent_granted?("background_location")

    current_user.record_consent!("background_location", granted: false, version: nil,
                                 context: { ip: request.remote_ip, user_agent: request.user_agent, source: source })
  end

  def user_params
    permitted = [
      :avatar, :username, :bio, :birthdate, :gender,
      :share_location, :interested_in, :invisible,
      :city, :state, :coupon_code,
      { hobbies_list: [] },
      { album_photos: [] }
    ]
    # Mais sobre você / Estilo de vida / Lugares / O que você procura (ProfileDetails)
    if User.profile_details?
      permitted += [ :looking_for, :height_cm, :occupation, :education_level, :zodiac_sign,
                     :drinking, :smoking, :pets, :kids,
                     { languages: [] }, { exercise: [] }, { favorite_places: [] } ]
    end
    params.require(:user).permit(*permitted)
  end

  # Ids dos anexos do álbum na ordem em que ficaram em Editar Perfil
  def album_order_param
    params.require(:user).permit(album_order: [])[:album_order]
  end

end