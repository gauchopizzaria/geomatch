module Api
  module V1
    module Admin
      # GET /api/v1/admin/feature_adoption?days=30 — dos usuários ativos no período, quantos %
      # usaram cada recurso. Só o que o app registra (busca por cidade e mapa 3D não têm rastro).
      class FeatureAdoptionController < BaseController
        def show
          days   = days_param(30)
          since  = days.days.ago
          active = User.where("last_seen_at > ?", since)
          total  = active.count
          ids    = active.select(:id)
          recent = Message.where(created_at: since.., sender_id: ids)

          used = {
            voice:        recent.joins(:audio_attachment).distinct.count(:sender_id),
            photo:        recent.joins(:photo_attachment).distinct.count(:sender_id),
            reactions:    Reaction.where(created_at: since.., user_id: ids).distinct.count(:user_id),
            stories:      Story.where(created_at: since.., user_id: ids).distinct.count(:user_id),
            prompts:      ProfilePrompt.unscoped.where(user_id: ids).distinct.count(:user_id),
            prompt_reply: Message.column_names.include?("prompt_key") ? recent.where.not(prompt_key: nil).distinct.count(:sender_id) : 0,
            mimos:        MimoTransaction.completed.where(created_at: since.., sender_id: ids).distinct.count(:sender_id),
            safety:       SafetyEvent.where(created_at: since.., user_id: ids).distinct.count(:user_id)
          }
          labels = {
            voice: "Mensagens de voz", photo: "Fotos no chat", reactions: "Reações em mensagens",
            stories: "Publicou story", prompts: "Respondeu prompts do perfil", prompt_reply: "Respondeu prompt de alguém",
            mimos: "Mandou mimo", safety: "Usou a Central de Segurança"
          }

          render json: { period_days: days, active_users: total,
                         features: used.map { |key, count| { key: key, label: labels[key], pct: pct(count, total) } } }
        end
      end
    end
  end
end
