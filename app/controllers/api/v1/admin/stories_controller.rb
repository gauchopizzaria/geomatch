module Api
  module V1
    module Admin
      # Stories na Central: GET /api/v1/admin/stories?status=reported, DELETE /stories/:id.
      # O app ainda não tem denúncia de story, então "reported" lista vazio e reports_count é 0.
      class StoriesController < BaseController
        def index
          hours = AppConfig.app(:stories_hours).to_i
          active = Story.where("stories.created_at >= ?", hours.hours.ago)
          list = params[:status] == "reported" ? Story.none : active.includes(:user, media_attachment: :blob).order(created_at: :desc).limit(100)

          render json: {
            stories: list.map { |story| story_json(story, hours) },
            stats: { active: active.count, reported: 0, posted_24h: Story.where("created_at >= ?", 24.hours.ago).count, avg_views: nil }
          }
        end

        def destroy
          story = Story.find(params[:id])
          audit!("story_removed", story, user_id: story.user_id, caption: story.caption.to_s.first(80))
          story.destroy!
          render json: { id: story.id, removed: true }
        end

        private

        def story_json(story, hours)
          media = story.media
          { id: story.id, user: { id: story.user_id, name: story.user&.display_name },
            created_at: story.created_at.iso8601, expires_at: (story.created_at + hours.hours).iso8601,
            views: nil, reports_count: 0,
            media_url: media.attached? ? Rails.application.routes.url_helpers.rails_blob_path(media, only_path: true) : nil,
            kind: media.attached? && media.content_type.to_s.start_with?("video") ? "video" : "photo",
            caption: story.caption }
        end
      end
    end
  end
end
