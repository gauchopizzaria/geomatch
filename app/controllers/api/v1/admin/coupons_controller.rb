module Api
  module V1
    module Admin
      # "Cupons e parcerias" (item 15 do painel do ADM 2), no grupo Receita.
      #   GET   /api/v1/admin/coupons                → cupons e lotes, com resultado
      #   POST  /api/v1/admin/coupons                → cria (um código, ou um lote de códigos únicos)
      #   PATCH /api/v1/admin/coupons/:id            → pausa/retoma e muda prazo/vagas (nunca apaga)
      #   GET   /api/v1/admin/coupons/batch/:key.csv → os códigos de um lote
      # Cada cupom tem link (/cupom/CODIGO) e QR Code. Tudo vai para a Auditoria.
      class CouponsController < BaseController
        MAX_BATCH = 2000

        def index
          return render(json: { coupons: [], details: false }) unless Coupon.details?

          singles = Coupon.where(batch_key: nil).order(created_at: :desc).limit(200).to_a
          batches = Coupon.where.not(batch_key: nil).group(:batch_key).pluck(:batch_key, Arel.sql("MIN(id)"), Arel.sql("COUNT(*)"), Arel.sql("SUM(used_count)"))
          render json: {
            details: true, plans: Coupon::PLAN_CODES, kinds: Coupon::KINDS,
            coupons: singles.map { |c| coupon_json(c) } + batches.map { |key, first_id, count, used| batch_json(key, first_id, count, used) }
          }
        end

        def create
          attrs = coupon_params
          plan_code = params.dig(:coupon, :plan_code).to_s
          return render(json: { error: "Escolha Plus ou Gold." }, status: :unprocessable_entity) unless Coupon::PLAN_CODES.include?(plan_code)

          attrs.merge!(discount_type: "free_access", plan_codes: [ plan_code ], active: true, created_by_id: current_api_user.id)
          count = params.dig(:coupon, :batch_count).to_i
          if count > 1
            return render(json: { error: "Lote de 2 a #{MAX_BATCH} códigos." }, status: :unprocessable_entity) if count > MAX_BATCH

            key = "L#{SecureRandom.alphanumeric(6).upcase}"
            prefix = attrs[:code].to_s.upcase.gsub(/[^A-Z0-9]/, "").first(10).presence || "GM"
            Coupon.transaction do
              count.times { Coupon.create!(attrs.merge(code: "#{prefix}-#{SecureRandom.alphanumeric(8).upcase}", kind: "unique", usage_limit: 1, batch_key: key)) }
            end
            audit!("coupon_created", 0, lote: key, codigos: count, plano: plan_code, dias: attrs[:duration_days])
            return render(json: { batch_key: key, count: count }, status: :created)
          end

          attrs[:code] = attrs[:code].presence || "GM#{SecureRandom.alphanumeric(6).upcase}"
          coupon = Coupon.new(attrs)
          if coupon.save
            audit!("coupon_created", coupon, codigo: coupon.code, plano: plan_code, dias: coupon.duration_days, vagas: coupon.usage_limit, tipo: coupon.kind_label)
            render json: { coupon: coupon_json(coupon) }, status: :created
          else
            render json: { error: coupon.errors.full_messages.to_sentence }, status: :unprocessable_entity
          end
        end

        def update
          coupons = params[:id].to_s.start_with?("L") ? Coupon.where(batch_key: params[:id]) : Coupon.where(id: params[:id])
          return render(json: { error: "Cupom não encontrado." }, status: :not_found) if coupons.empty?

          changes = params.require(:coupon).permit(:active, :expires_at, :usage_limit, :description, :partner).to_h
          changes.delete("usage_limit") if params[:id].to_s.start_with?("L") # códigos únicos: 1 vaga cada
          coupons.each { |c| c.update!(changes) }
          audit!("coupon_updated", coupons.first, codigo: coupons.first.batch_key || coupons.first.code, mudancas: changes)
          render json: { ok: true }
        rescue ActiveRecord::RecordInvalid => e
          render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
        end

        def batch
          codes = Coupon.where(batch_key: params[:key]).order(:id).pluck(:code, :used_count)
          return render(json: { error: "Lote não encontrado." }, status: :not_found) if codes.empty?

          audit!("coupon_batch_downloaded", 0, lote: params[:key], codigos: codes.size)
          csv = ([ "codigo,link,usado" ] + codes.map { |code, used| "#{code},#{link_for(code)},#{used.to_i.positive? ? 'sim' : 'não'}" }).join("\n")
          send_data "\xEF\xBB\xBF#{csv}", filename: "geomatch_cupons_#{params[:key]}.csv", type: "text/csv; charset=utf-8"
        end

        private

        def coupon_params
          permitted = params.require(:coupon).permit(:code, :description, :duration_days, :usage_limit, :expires_at, :starts_at,
                                                     :kind, :partner, :new_accounts_only, :target_email).to_h.symbolize_keys
          permitted[:code] = permitted[:code].to_s.strip.upcase if permitted.key?(:code)
          permitted[:target_email] = permitted[:target_email].to_s.strip.downcase.presence if permitted.key?(:target_email)
          permitted[:kind] = "event" unless Coupon::KINDS.key?(permitted[:kind].to_s)
          permitted
        end

        def link_for(code)
          "#{ENV.fetch('APP_BASE_URL', 'https://geomatchbr.com.br').chomp('/')}/cupom/#{code}"
        end

        def qr_svg(text)
          RQRCode::QRCode.new(text, level: :m).as_svg(module_size: 4, standalone: true, use_path: true, viewbox: true)
        end

        # Resultado: quantos ativaram, quantas contas novas e quantos assinaram depois
        def results(coupon_ids)
          uses = UserCoupon.where(coupon_id: coupon_ids)
          paid = Payment.approved.joins("INNER JOIN user_coupons uc ON uc.user_id = payments.user_id")
                        .where("uc.coupon_id IN (?) AND payments.created_at > uc.applied_at", coupon_ids)
                        .where(payment_type: %w[plan_purchase subscription_charge]) # assinou de verdade
                        .distinct.count(:user_id)
          { activated: uses.count, new_accounts: UserCoupon.column_names.include?("new_account") ? uses.where(new_account: true).count : 0, subscribed_after: paid }
        rescue StandardError
          { activated: UserCoupon.where(coupon_id: coupon_ids).count, new_accounts: 0, subscribed_after: 0 }
        end

        def coupon_json(c)
          {
            id: c.id, code: c.code, kind: c.kind, kind_label: c.kind_label, partner: c.partner, description: c.description,
            plan_code: Array(c.plan_codes).first, duration_days: c.duration_days, usage_limit: c.usage_limit, used_count: c.used_count,
            starts_at: c.starts_at, expires_at: c.expires_at, active: c.active, available: c.available?,
            new_accounts_only: c.new_accounts_only, target_email: c.target_email,
            link: link_for(c.code), qr_svg: qr_svg(link_for(c.code)), results: results([ c.id ]), created_at: c.created_at
          }
        end

        def batch_json(key, first_id, count, used)
          first = Coupon.find(first_id)
          coupon_json(first).merge(id: key, code: "#{count} códigos únicos", batch_key: key, batch_count: count,
                                   usage_limit: count, used_count: used.to_i, link: nil, qr_svg: nil,
                                   results: results(Coupon.where(batch_key: key).select(:id)))
        end
      end
    end
  end
end
