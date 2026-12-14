# Avisos de Pix recebido do Banco Inter (registrado com bin/rails inter:webhook).
# O Inter faz POST em <url>/pix com { "pix": [ { "txid": "...", "valor": "...", ... } ] }.
#
# O aviso NÃO é confiável por si só (a rota é pública): ele só dispara a consulta da
# cobrança no próprio Inter (PixChargeSyncJob → PixChargeService.sync!), que é quem
# decide se foi pago. txid desconhecido é ignorado. Responde 200 sempre, para o Inter
# não ficar reenviando.
module Webhooks
  class InterController < ActionController::Base
    protect_from_forgery with: :null_session

    MAX_ITEMS = 50

    def create
      txids = Array(params[:pix]).first(MAX_ITEMS).filter_map do |pix|
        pix.is_a?(ActionController::Parameters) || pix.is_a?(Hash) ? pix[:txid].to_s.presence : nil
      end

      Payment.where(pix_txid: txids.uniq).pluck(:id).each { |id| PixChargeSyncJob.perform_later(id) } if txids.any?

      head :ok
    rescue StandardError => e
      Rails.logger.error "[Webhooks::InterController] #{e.class}: #{e.message}"
      head :ok
    end
  end
end
