# app/channels/application_cable/connection.rb
module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      self.current_user = find_verified_user
    end

    private

    def find_verified_user
      # se estiver usando Devise:
      user = env['warden'].user
      # Conta banida não recebe nada em tempo real (item 10 do documento do painel)
      return reject_unauthorized_connection if user.nil? || user.banned?

      user

      # se usa token na query string:
      # User.find_by(api_token: request.params[:token]) || reject_unauthorized_connection
    end
  end
end
