# app/controllers/stories_controller.rb
class StoriesController < ApplicationController
  # Assumindo que você usa Devise ou outro sistema de autenticação
  before_action :authenticate_user!
  # Opcional: Desabilitar CSRF para API, mas o frontend envia o token
  # skip_before_action :verify_authenticity_token, only: [:create]

    # GET /stories
  # Retorna stories próximos ao usuário logado
  def index
    # 1. Obter a localização do usuário logado
    current_lat = current_user.latitude
    current_lng = current_user.longitude

    if current_lat.present? && current_lng.present?
      # 2. Buscar stories próximos (ex: 50 km)
      # Excluir stories muito antigos (ex: 24 horas)
      @stories = Story.nearby(current_lat, current_lng, 50)
                      .where('stories.created_at >= ?', AppConfig.app(:stories_hours).to_i.hours.ago) # duração: Central
                      .where(user_id: visible_author_ids)
                      .includes(:user)
                      .distinct
                      .order(created_at: :desc)
    else
      @stories = []
    end

    # 3. Responder com JSON
    # CORREÇÃO: Usar .to_a para garantir que o as_json customizado do modelo seja chamado
    # em cada story, e não na coleção ActiveRecord::Relation.
    render json: @stories.to_a.as_json
  end

  # POST /stories
  # Cria um novo story
  def create
    # Stories desligados na Central de administração
    unless AppConfig.app(:stories_enabled) == true
      return render json: { error: 'Stories estão desligados no momento.' }, status: :forbidden
    end

    # 1. Criar o story associado ao usuário logado
    @story = current_user.stories.new(story_params)

    # 2. Adicionar a localização atual do usuário ao story
    @story.latitude = current_user.latitude
    @story.longitude = current_user.longitude

    # Filtro de fotos (PhotoGate, item 11 do painel): em análise ou barrado, o story
    # não é publicado agora — fica guardado e sai quando for liberado
    if @story.valid? && @story.media.attached?
      admission = PhotoGate.admit(user: current_user, kind: "story", file: story_params[:media],
                                  details: { caption: @story.caption, latitude: @story.latitude, longitude: @story.longitude })
      unless admission.pass?
        status = admission.status == :error ? :unprocessable_entity : :accepted
        return render json: { held: admission.status != :error, message: admission.message, error: (admission.message if admission.status == :error) }, status: status
      end
      @story.media.attach(admission.attachable) if admission.review # reaproveita o arquivo já enviado
    end

    if @story.save
      # 3. Responder com sucesso
      render json: { message: 'Story publicado com sucesso!', story: @story.as_json }, status: :created
    else
      # 4. Responder com erro
      render json: { error: @story.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end
  end

  private

  # Autores cujos stories eu posso ver: fora quem bloqueei ou me bloqueou, contas
  # ocultas, congeladas, banidas e quem não autorizou a localização
  # (User.sharing_location). Os meus aparecem sempre.
  def visible_author_ids
    others = User.visible
                 .where(banned_at: nil)
                 .sharing_location
                 .where.not(id: current_user.excluded_user_ids)
                 .select(:id)
    User.where(id: others).or(User.where(id: current_user.id)).select(:id)
  end

  def story_params
    # Permitir o anexo de mídia (Active Storage) e a legenda
    params.require(:story).permit(:caption, :media)
  end
end