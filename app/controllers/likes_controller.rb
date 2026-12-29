# "Dar um oi" (Like). O oi vale 24 horas (Like::OI_DURATION): se a outra pessoa também
# der oi nesse tempo, vocês se conectam (Match) e a conversa abre. A recusa ("Pular",
# Like is_like: false) nunca conta como oi. As rotas e o banco ainda falam em like/match;
# as telas, em oi e conexão.
class LikesController < ApplicationController
  before_action :authenticate_user!

  # Deu oi de volta pela tela de Conexões ou pelo perfil: depois do "Vocês se conectaram"
  # a conversa abre sozinha (dá tempo de ver a animação; "Conversar agora" abre na hora)
  MATCH_AUTO_FORWARD_MS = 4500

  def create
    liked_user = User.find(params[:user_id])

    # 1. VERIFICAÇÃO DE LIMITE
    unless current_user.can_like?
      return render(json: { status: "limit", upgrade_required: true }, status: :forbidden) if request.format.json?

      respond_to do |format|
        # --- MUDANÇA AQUI: Usa 'update' no container específico ---
        format.turbo_stream {
          streams = [ turbo_stream.update("upgrade-modal-container", partial: "shared/upgrade_modal", locals: { type: 'likes' }) ]
          # Perfil: o botão de oi tinha mudado no toque — volta ao estado de antes
          streams << profile_heart_stream(liked_user, liked: false) if params[:source] == "profile"
          render turbo_stream: streams
        }
        format.html { redirect_to return_path, alert: "Você atingiu seu limite de ois por agora." }
      end
      return
    end
    # =======================================================

    # Evitar duplicações (o índice único de likes não deixa duas linhas para o par):
    #   - o "Pular" antigo dá lugar ao oi;
    #   - oi vencido sem conexão: apaga ele e o aviso dele e cria um oi novo.
    existing = Like.find_by(liker_id: current_user.id, liked_id: liked_user.id)
    if existing && (existing.is_like == false || (existing.expired? && match_with(liked_user).nil?))
      Notification.where(notifiable: existing).delete_all
      existing.destroy
      existing = nil
    end

    if existing
      return render json: like_json(existing) if request.format.json?
      # Se veio do MAPA, apenas fecha o popup (ok)
      return head :ok if params[:source] == "map"

      # Galeria (Explorar cidades): botão de oi marcado + "Você já deu oi …", sem sair da galeria
      if gallery_stream?
        return render turbo_stream: [ gallery_heart_stream(liked_user),
                                      turbo_stream.append("body", partial: "shared/already_liked_toast",
                                                                  locals: { first_name: first_name_of(liked_user) }) ]
      end

      # Perfil: botão de oi marcado + o banner "Você já deu oi …", sem sair da tela e sem duplicar
      if profile_stream?
        return render turbo_stream: [ profile_heart_stream(liked_user, liked: true),
                                      turbo_stream.append("body", partial: "shared/already_liked_toast",
                                                                  locals: { first_name: first_name_of(liked_user) }) ]
      end

      # Já deu oi e já estão conectados: leva para a conversa em vez de só avisar
      if (match = match_with(liked_user))
        return redirect_to match_path(match), status: :see_other, notice: "Vocês já estão conectados. Que tal mandar uma mensagem?"
      end
      # Banner "Você já deu oi …" na tela de volta (layout: flash[:already_liked])
      flash[:already_liked] = first_name_of(liked_user)
      return redirect_to return_path, status: :see_other
    end

    @like = Like.new(liker_id: current_user.id, liked_id: liked_user.id)

    if @like.save
      # Pessoa passada no Início: conta para o anúncio (AdSlot — 1 a cada 13)
      AdSlot.record_swipe!(current_user) if params[:source].blank?

      # =====================================================
      # 2. INCREMENTA O CONTADOR (NOVO)
      # =====================================================
      current_user.increment_likes!
      # =====================================================

      # A outra pessoa já tinha dado oi e ele ainda vale → CONEXÃO. Só oi ativo: o "Pular"
      # (is_like false) não conta, nem o oi que já passou das 24 horas.
      their_oi = Like.active.find_by(liker_id: liked_user.id, liked_id: current_user.id)
      if their_oi

        existing_match = Match.where(
          "(user_id = ? AND matched_user_id = ?) OR (user_id = ? AND matched_user_id = ?)",
          current_user.id, liked_user.id,
          liked_user.id, current_user.id 
        ).first

        match = existing_match
        unless existing_match
          user_id = [current_user.id, liked_user.id].min
          matched_user_id = [current_user.id, liked_user.id].max
          match = Match.create!(user_id: user_id, matched_user_id: matched_user_id, status: "matched")
        end
        # Conectados: os dois ois não vencem mais
        [ @like, their_oi ].each(&:keep_forever!)
        # Laço de lugar do aviso ("Vocês estão no mesmo bairro hoje"), da posição atual
        match.remember_place!(ConnectionPlace.resolve(current_user, liked_user)) if match.place_headline.nil?
        # Já conversavam (ex.: começaram pelo "Mensagem" do mapa): não é uma conexão "nova"
        already_talking = existing_match.present? && match.messages.exists?

        # 🔔 Aviso de CONEXÃO
        notification = Notification.create(
          recipient: liked_user,
          actor: current_user,
          action: "vocês se conectaram!",
          notifiable: match
        )

        NotificationBroadcastJob.perform_later(notification)

        # --- RETORNO DA CONEXÃO ---
        # Conexão não se desfaz: o mapa leva direto para a conversa
        if request.format.json?
          render json: { status: "match", match_path: match_path(match) }
        elsif params[:source] == "map"
          redirect_to match_path(match)
        elsif already_talking
          # Sem aviso de conexão nova: o oi vale e a pessoa vai para a conversa que já existe
          redirect_to match_path(match), status: :see_other, notice: "Oi enviado! Vocês já estão conversando."
        else
          # Conexões e perfil: "Vocês se conectaram" e, sozinho em alguns segundos, a conversa.
          # O card de quem deu oi sai da lista na hora (virou conexão, vai para Mensagens).
          from_likes = %w[likes profile].include?(params[:source])
          respond_to do |format|
            format.turbo_stream do
              streams = [ turbo_stream.append("body",
                partial: "shared/match_modal",
                locals: {
                  left_name:    current_user.display_name,
                  right_name:   liked_user.display_name,
                  left_avatar:  current_user.avatar.attached? ? url_for(current_user.avatar) : nil,
                  right_avatar: liked_user.avatar.attached?   ? url_for(liked_user.avatar)   : nil,
                  message_path: match_path(match),
                  # Galeria: "Continuar explorando" só fecha o modal (fica na mesma rolagem)
                  dismiss_path: params[:source] == "gallery" ? "#" : return_path,
                  dismiss_label: match_dismiss_label(from_likes),
                  auto_forward_ms: from_likes ? MATCH_AUTO_FORWARD_MS : 0,
                  # Distância entre as fotos na animação (nearby … state); sem lugar, nil
                  place_kind: (match.place_kind if match.place_headline),
                  place_headline: match.place_headline,
                  place_detail: match.place_detail
                }) ]
              streams << turbo_stream.remove("like-card-#{liked_user.id}") if params[:source] == "likes"
              streams << gallery_heart_stream(liked_user) if params[:source] == "gallery"
              if params[:source] == "profile"
                # Atrás do aviso o perfil já mostra o novo estado: oi marcado e
                # "Mandar mensagem" abrindo a conversa
                streams << profile_heart_stream(liked_user, liked: true)
                streams << turbo_stream.replace("profile-message-#{liked_user.id}",
                                                partial: "users/profile_message_button",
                                                locals: { user: liked_user, match: match })
              end
              render turbo_stream: streams
            end
            format.html { redirect_to match_path(match), status: :see_other, notice: "Vocês se conectaram! 🎉" }
          end
        end

      else
        # 🔔 Aviso de OI RECEBIDO
        notification = Notification.create(
          recipient: liked_user,
          actor: current_user,
          action: "te deu um oi",
          notifiable: @like
        )

        # Só avisa depois da janela para desfazer: quem desfaz o oi não notifica
        NotificationBroadcastJob.set(wait: Like::UNDO_WINDOW).perform_later(notification)

        # --- RETORNO DO OI (sem conexão ainda) ---
        if request.format.json?
          render json: like_json(@like), status: :created
        elsif params[:source] == "map"
          # Se veio do mapa, apenas diz OK (para o JS fechar o popup)
          head :ok
        elsif profile_stream?
          # Perfil: confirma o oi sem recarregar a página
          render turbo_stream: [ profile_heart_stream(liked_user, liked: true), toast_stream(oi_sent_message(liked_user)) ]
        elsif gallery_stream?
          # Galeria (Explorar cidades): oi marcado sem recarregar nem perder a rolagem
          render turbo_stream: [ gallery_heart_stream(liked_user), toast_stream(oi_sent_message(liked_user)) ]
        else
          # Início: próximo perfil, com o aviso "Oi enviado para … Vale por 24 horas"
          # no topo (users/_oi_sent_banner, link para a aba "Ois enviados")
          flash[:oi_sent] = { "name" => first_name_of(liked_user), "id" => liked_user.id }
          redirect_to return_path
        end
      end

    else
      # Erro ao salvar
      if request.format.json?
        render json: { error: "Não foi possível enviar o oi." }, status: :unprocessable_entity
      elsif params[:source] == "map"
        head :unprocessable_entity
      else
        redirect_to return_path, alert: "Não foi possível enviar o oi."
      end
    end

  rescue => e
    Rails.logger.error("Erro ao dar oi: #{e.message}")
    if request.format.json?
      render json: { error: "Erro interno no servidor." }, status: :internal_server_error
    elsif params[:source] == "map"
      head :internal_server_error
    else
      redirect_to return_path, alert: "Erro interno no servidor."
    end
  end

  # DELETE /likes/:id — desfazer o oi pelo mapa, só dentro da janela (Like::UNDO_WINDOW).
  # Apaga o oi e o aviso (que ainda não foi enviado) e devolve o oi ao saldo do plano
  # Free. Oi que virou conexão não se desfaz.
  def destroy
    like = current_user.likes.positive.find_by(id: params[:id])
    return render(json: { error: "Oi não encontrado." }, status: :not_found) unless like

    if !like.undoable? || match_between?(current_user.id, like.liked_id)
      return render json: like_json(like).merge(error: "Esse oi já está valendo e não dá mais para desfazer."),
                    status: :unprocessable_entity
    end

    Like.transaction do
      Notification.where(notifiable: like).delete_all
      like.destroy!
      refund_like!(like)
    end

    render json: { status: "unliked", user_id: like.liked_id }
  end

  private

  def like_json(like)
    { status: "liked", like_id: like.id, user_id: like.liked_id, undo_seconds: like.undo_seconds_left }
  end

  def first_name_of(user)
    user.display_name.to_s.split.first.presence || "essa pessoa"
  end

  def oi_sent_message(user)
    "Oi enviado para #{first_name_of(user)}. Vale por 24 horas."
  end

  def profile_stream?
    params[:source] == "profile" && request.format.turbo_stream?
  end

  def gallery_stream?
    params[:source] == "gallery" && request.format.turbo_stream?
  end

  def gallery_heart_stream(user)
    turbo_stream.replace("gallery-like-#{user.id}", partial: "discover3d/like_button",
                                                    locals: { user: user, liked: true })
  end

  def match_dismiss_label(from_likes)
    return "Agora não" if from_likes
    return "Continuar explorando" if params[:source] == "gallery"

    "Continuar vendo perfis"
  end

  def profile_heart_stream(user, liked:)
    turbo_stream.replace("profile-like-#{user.id}", partial: "users/profile_like_button",
                                                    locals: { user: user, liked: liked, match: match_with(user) })
  end

  def toast_stream(message, type: "notice")
    turbo_stream.prepend("toast-container", partial: "shared/toast", locals: { message: message, type: type })
  end

  def match_with(other)
    Match.where("(user_id = :a AND matched_user_id = :b) OR (user_id = :b AND matched_user_id = :a)",
                a: current_user.id, b: other.id).first
  end

  def match_between?(a, b)
    Match.where("(user_id = :a AND matched_user_id = :b) OR (user_id = :b AND matched_user_id = :a)", a: a, b: b).exists?
  end

  # O oi desfeito não conta no limite do plano Free. (A janela é de segundos e o
  # contador zera a cada 5 h: ele sempre foi contado no período atual.)
  def refund_like!(_like)
    return if current_user.likes_count.to_i <= 0

    current_user.decrement!(:likes_count)
  end

  # "Dar oi de volta" pela tela de Conexões (source=likes) volta para ela —
  # inclusive ao fechar o aviso de conexão. Pelo perfil (source=profile) fica no
  # perfil; pela galeria de Explorar cidades (source=gallery), na mesma busca
  # (estado/cidade/sexo). Os demais fluxos seguem para o Início.
  def return_path
    case params[:source]
    when "likes"   then notifications_path
    when "profile" then user_path(params[:user_id])
    when "gallery" then gallery_return_path
    else lead_path
    end
  end

  # A busca de onde o oi veio (return_to = caminho da galeria com os filtros).
  # Só aceita a própria galeria: nada de redirecionar para fora a partir de um parâmetro.
  def gallery_return_path
    path = params[:return_to].to_s
    gallery = discover_3d_gallery_path
    path == gallery || path.start_with?("#{gallery}?") ? path : gallery
  end
end