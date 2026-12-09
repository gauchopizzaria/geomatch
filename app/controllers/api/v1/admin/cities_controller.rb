module Api
  module V1
    module Admin
      # GET /api/v1/admin/cities — densidade e saúde de cada cidade (ver CityStats)
      class CitiesController < BaseController
        def index
          rows = Rails.cache.fetch("admin/cities", expires_in: 5.minutes) { CityStats.call }
          render json: { cities: rows }
        end
      end
    end
  end
end
