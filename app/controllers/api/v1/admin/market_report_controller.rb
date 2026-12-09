module Api
  module V1
    module Admin
      # GET /api/v1/admin/market_report?city&days — relatório para parceiros (ver MarketReport)
      class MarketReportController < BaseController
        def show
          render json: MarketReport.call(city: params[:city].to_s.strip, days: days_param(30))
        end
      end
    end
  end
end
