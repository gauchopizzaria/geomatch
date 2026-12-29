module Api
  module V1
    # POST /api/v1/app_state — o mesmo de /app/estado para os apps que falam com a API
    # (JWT): { platform: "android"|"ios", version: "2.4.1", permission: "always"|"when_in_use"|"denied" }
    class AppStatesController < BaseController
      def create
        platform = params[:platform].to_s
        AppState.record!(current_api_user, platform: platform, version: params[:version], permission: params[:permission])
        render json: { notice: AppState.notice(platform: platform, version: params[:version]) }
      end
    end
  end
end
