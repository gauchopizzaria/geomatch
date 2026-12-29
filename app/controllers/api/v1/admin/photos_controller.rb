module Api
  module V1
    module Admin
      # Fila do filtro de fotos (item 11 do painel do ADM 2). Ver PhotoFilter/PhotoGate.
      #
      #   GET   /api/v1/admin/photos?status=pending|waiting|blocked|approved
      #   POST  /api/v1/admin/photos/:id/approve   "Liberar"
      #   POST  /api/v1/admin/photos/:id/block     "Barrar"
      #   PATCH /api/v1/admin/photos/settings      liga/desliga e notas de corte (só o dono)
      class PhotosController < BaseController
        before_action :require_owner!, only: :settings

        def index
          return render(json: { available: false, filter: filter_json, items: [], counts: {} }) unless PhotoReview.available?

          status = PhotoReview::STATUSES.include?(params[:status]) ? params[:status] : "pending"
          scope = PhotoReview.where(status: status).includes(:user, :reviewed_by)
          scope = status == "pending" ? scope.queue : scope.order(updated_at: :desc)
          render json: {
            available: true, filter: filter_json,
            counts: PhotoReview.where(created_at: 30.days.ago..).or(PhotoReview.where(status: %w[pending waiting])).group(:status).count,
            items: scope.limit(60).map { |review| review_json(review) }
          }
        end

        def approve
          review = PhotoReview.find(params[:id])
          review.approve!(current_api_user)
          audit!("photo_approved", review.user_id, foto: review.id, tipo: review.kind_label, nota: review.score&.to_f)
          render json: { ok: true, item: review_json(review.reload) }
        end

        def block
          review = PhotoReview.find(params[:id])
          review.block!(current_api_user)
          audit!("photo_blocked", review.user_id, foto: review.id, tipo: review.kind_label, nota: review.score&.to_f)
          render json: { ok: true, item: review_json(review.reload) }
        end

        def settings
          incoming = params.require(:filter).permit(:enabled, :review_min, :block_min).to_h
          changes = {}
          changes["photo_filter_enabled"] = ActiveModel::Type::Boolean.new.cast(incoming["enabled"]) == true if incoming.key?("enabled")
          changes["photo_filter_review_min"] = incoming["review_min"].to_i if incoming.key?("review_min")
          changes["photo_filter_block_min"] = incoming["block_min"].to_i if incoming.key?("block_min")

          review_min = changes.fetch("photo_filter_review_min", PhotoFilter.review_min).to_i
          block_min = changes.fetch("photo_filter_block_min", PhotoFilter.block_min).to_i
          unless review_min.between?(1, 99) && block_min.between?(2, 100) && review_min < block_min
            return render(json: { error: "As notas vão de 1 a 100, e a da fila precisa ser menor que a de barrar." }, status: :unprocessable_entity)
          end
          if changes["photo_filter_enabled"] && !(PhotoFilter.configured? && PhotoReview.available?)
            return render(json: { error: "Faltam as chaves da Amazon no servidor ou o SQL da tabela photo_reviews." }, status: :unprocessable_entity)
          end

          AppConfig.update_app_settings!(changes)
          audit!("photo_filter_settings", 0, changes: changes)
          render json: { filter: filter_json }
        end

        private

        def filter_json
          {
            enabled: PhotoFilter.enabled?, switched_on: AppConfig.app(:photo_filter_enabled) == true,
            configured: PhotoFilter.configured?, table: PhotoReview.available?,
            review_min: PhotoFilter.review_min.to_i, block_min: PhotoFilter.block_min.to_i,
            owner: AdminRoles.owner?(current_api_user)
          }
        end

        def review_json(review)
          blob = review.blob
          {
            id: review.id, kind: review.kind, kind_label: review.kind_label, status: review.status, source: review.source,
            score: review.score&.to_f, labels: Array(review.labels).first(4).map { |l| { name: l["Name"], confidence: l["Confidence"].to_f.round } },
            note: review.details["note"], already_live: review.details["already_live"] == true,
            appealed: review.appealed_at.present?, appealed_at: review.appealed_at,
            created_at: review.created_at, reviewed_at: review.reviewed_at,
            reviewed_by: review.reviewed_by&.display_name,
            image_url: blob && !blob.content_type.to_s.start_with?("video/") ? Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true) : nil,
            video_url: blob && blob.content_type.to_s.start_with?("video/") ? Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true) : nil,
            user: review.user && { id: review.user.id, name: review.user.display_name, email: review.user.email, banned: review.user.banned? }
          }
        end
      end
    end
  end
end
