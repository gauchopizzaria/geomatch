module Api
  module V1
    module Admin
      # Mimos na Central de administração: catálogo (itens, níveis, categorias, preços),
      # regras e taxas, números e envios, estorno.
      #
      #   GET    /api/v1/admin/mimos/catalog
      #   POST   /api/v1/admin/mimos/items              PATCH/DELETE /items/:id
      #   POST   /api/v1/admin/mimos/categories         PATCH /categories/:id
      #   PATCH  /api/v1/admin/mimos/reorder            { categories: [ids] }
      #   POST   /api/v1/admin/mimos/bulk_price         { category_id, percent, round_90 }
      #   PATCH  /api/v1/admin/mimos/settings           { settings: {...} }
      #   GET    /api/v1/admin/mimos/analytics?days=30
      #   GET    /api/v1/admin/mimos/transactions?page&status&q
      #   POST   /api/v1/admin/mimos/transactions/:id/refund { reason }
      #
      # O app lê tudo daqui: MimoItem (itens e níveis), MimoItem.categories e
      # AppConfig.mimo_settings (taxas e limites) — mudou aqui, mudou no app.
      class MimosController < BaseController
        TIER_KEYS = MimoItem::TIER_KEYS

        # ── Catálogo ─────────────────────────────────────────────────
        def catalog
          render json: catalog_json
        end

        def create_item
          item = MimoItem.new(position: next_item_position)
          nil if apply_item!(item, created: true)
        end

        def update_item
          item = MimoItem.unarchived.find(params[:id])
          apply_item!(item, created: false)
        end

        # Remoção suave: some do app e do painel, o histórico de envios continua
        def destroy_item
          item = MimoItem.unarchived.find(params[:id])
          item.update_columns(active: false, archived_at: Time.current, updated_at: Time.current)
          audit!("mimo_item_archived", item, name: item.name)
          render json: { id: item.id, archived: true }
        end

        def create_category
          name = params.dig(:category, :name).to_s.strip
          return render(json: { error: "Dê um nome à categoria." }, status: :unprocessable_entity) if name.empty?

          rows = saved_categories
          all  = MimoItem.categories(include_inactive: true)
          id   = [ all.map { |c| c[:id] }.max.to_i, rows.map { |r| r["id"].to_i }.max.to_i ].max + 1
          key  = unique_category_key(name, all.map { |c| c[:key] })
          rows << { "id" => id, "key" => key, "name" => name, "icon" => params.dig(:category, :icon).presence || "🎁",
                    "position" => all.size + 1, "active" => params.dig(:category, :active) != false && params.dig(:category, :active) != "false" }
          AppConfig.set("mimo_categories", rows)
          audit!("mimo_category_created", 0, name: name, key: key)
          render json: { category: category_json(MimoItem.categories(include_inactive: true).find { |c| c[:id] == id }) }, status: :created
        end

        def update_category
          category = MimoItem.categories(include_inactive: true).find { |c| c[:id] == params[:id].to_i }
          return api_not_found("Categoria não encontrada.") unless category

          changes = params.require(:category).permit(:name, :icon, :active).to_h
          upsert_category(category) do |row|
            row["name"]   = changes["name"].to_s.strip if changes["name"].present?
            row["icon"]   = changes["icon"].to_s.strip if changes["icon"].present?
            row["active"] = ActiveModel::Type::Boolean.new.cast(changes["active"]) if changes.key?("active")
          end
          audit!("mimo_category_updated", 0, key: category[:key], changes: changes)
          render json: { category: category_json(MimoItem.categories(include_inactive: true).find { |c| c[:id] == category[:id] }) }
        end

        def reorder
          ids = Array(params[:categories]).map(&:to_i)
          all = MimoItem.categories(include_inactive: true)
          ids.each_with_index do |id, index|
            category = all.find { |c| c[:id] == id }
            upsert_category(category) { |row| row["position"] = index + 1 } if category
          end
          audit!("mimo_categories_reordered", 0, order: ids)
          render json: { ok: true }
        end

        def bulk_price
          percent = params[:percent].to_f
          return render(json: { error: "Informe uma variação diferente de zero." }, status: :unprocessable_entity) if percent.zero?

          scope = MimoItem.unarchived.where.not(tiers: [])
          if params[:category_id].present?
            category = MimoItem.categories(include_inactive: true).find { |c| c[:id] == params[:category_id].to_i }
            scope = scope.where(category: category&.dig(:key))
          end

          changed = skipped = 0
          scope.find_each do |item|
            tiers = item.tier_list.map do |tier|
              value = (tier[:price_cents] * (1 + percent / 100.0)).round
              value = [ 90, (value / 100.0).round * 100 - 10 ].max if ActiveModel::Type::Boolean.new.cast(params[:round_90])
              { "key" => tier[:key], "label" => tier[:label], "price_cents" => value }
            end
            prices = tiers.map { |t| t["price_cents"] }
            if prices.each_cons(2).all? { |a, b| a < b } && item.update(tiers: tiers, price_cents: prices.first, receiver_value_cents: receiver_value(prices.first))
              changed += 1
            else
              skipped += 1
            end
          end
          audit!("mimo_bulk_price", 0, percent: percent, category_id: params[:category_id], changed: changed, skipped: skipped)
          alert_price_change!("Preços dos mimos (#{changed} mimos)", "preço antigo", "#{percent.positive? ? '+' : ''}#{percent}%") if changed.positive?
          render json: catalog_json.merge(changed: changed, skipped: skipped)
        end

        # ── Regras e taxas ───────────────────────────────────────────
        def update_settings
          incoming = params.require(:settings).permit(
            :platform_fee_pct, :gateway_fee_pct, :custom_enabled, :custom_min_cents, :custom_max_cents,
            :phone_gift_enabled, :gift_claim_days, :daily_send_limit_cents, :min_withdrawal_cents,
            :min_deposit_cents, :kyc_required_to_withdraw, :thanks_enabled
          ).to_h
          bool = ActiveModel::Type::Boolean.new
          current = AppConfig.mimo_settings
          changes = {}

          if incoming.key?("platform_fee_pct") || incoming.key?("gateway_fee_pct")
            gateway  = incoming.fetch("gateway_fee_pct", current["gateway_fee_bp"] / 100.0).to_f
            platform = incoming.fetch("platform_fee_pct", (current["service_fee_bp"] - current["gateway_fee_bp"]) / 100.0).to_f
            return settings_error("As taxas não podem ser negativas.") if gateway.negative? || platform.negative?
            return settings_error("A soma das taxas não pode passar de 50%.") if gateway + platform > 50

            changes["gateway_fee_bp"] = (gateway * 100).round
            changes["service_fee_bp"] = ((platform + gateway) * 100).round
          end
          %w[custom_min_cents custom_max_cents daily_send_limit_cents min_withdrawal_cents min_deposit_cents gift_claim_days].each do |key|
            changes[key] = incoming[key].to_i if incoming.key?(key)
          end
          %w[custom_enabled phone_gift_enabled kyc_required_to_withdraw thanks_enabled].each do |key|
            changes[key] = bool.cast(incoming[key]) == true if incoming.key?(key)
          end

          merged = current.merge(changes)
          return settings_error("O mínimo do mimo personalizado precisa ser menor que o máximo.") if merged["custom_min_cents"] >= merged["custom_max_cents"]
          return settings_error("Valores mínimos precisam ser maiores que zero.") if merged["custom_min_cents"] <= 0 || merged["min_withdrawal_cents"] <= 0 || merged["min_deposit_cents"] <= 0
          if merged["min_withdrawal_cents"] > WithdrawalService::MINIMUM_CAP_CENTS
            return settings_error("O saque mínimo não pode passar de R$ 10.000,00.")
          end

          AppConfig.update_mimo_settings!(changes)
          audit!("mimo_settings_updated", 0, changes: changes)
          if changes.key?("service_fee_bp")
            alert_price_change!("Taxa dos mimos", "#{current['service_fee_bp'] / 100.0}%", "#{changes['service_fee_bp'] / 100.0}%")
          end
          render json: { settings: settings_json }
        end

        # ── Números ──────────────────────────────────────────────────
        def analytics
          render json: MimoAnalytics.new(days_param(30)).call
        end

        def transactions
          scope = MimoTransaction.includes(:sender, :receiver, :mimo_item, :payment).recent
          scope = filter_status(scope, params[:status])
          if params[:q].present?
            term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%"
            people = User.where("username ILIKE :t OR email ILIKE :t", t: term).select(:id)
            items  = MimoItem.where("name ILIKE ?", term).select(:id)
            scope  = scope.where(sender_id: people).or(scope.where(receiver_id: people))
                          .or(scope.where(mimo_item_id: items)).or(scope.where("item_label ILIKE ?", term))
          end
          rows, pagination = paginate(scope, per: 20)
          render json: { transactions: rows.map { |mimo| transaction_json(mimo) }, pagination: pagination }
        end

        def refund
          mimo = MimoTransaction.find(params[:id])
          MimoRefundService.call(mimo_transaction: mimo, reason: params[:reason].to_s.strip.presence)
          audit!("refund", mimo, reason: params[:reason].to_s.strip, amount_cents: mimo.price_cents,
                                 sender_id: mimo.sender_id, receiver_id: mimo.receiver_id)
          render json: { transaction: transaction_json(mimo.reload) }
        rescue MimoRefundService::InvalidStateError, MimoRefundService::ConfigurationError, MimoRefundService::ProviderError => e
          render json: { error: e.message }, status: :unprocessable_entity
        end

        private

        # ── Catálogo: formatos ──────────────────────────────────────
        def catalog_json
          stats = MimoTransaction.completed.where(created_at: 30.days.ago..).where.not(mimo_item_id: nil)
                                 .group(:mimo_item_id).pluck(:mimo_item_id, Arel.sql("COUNT(*)"), Arel.sql("SUM(price_cents)"))
                                 .to_h { |id, count, gmv| [ id, { sent_30d: count.to_i, gmv_30d_cents: gmv.to_i } ] }
          items = catalog_scope.ordered.group_by(&:category)

          {
            categories: MimoItem.categories(include_inactive: true).map do |category|
              category_json(category).merge(items: Array(items[category[:key]]).map { |item| item_json(item, stats[item.id]) })
            end,
            settings: settings_json
          }
        end

        # Com níveis (saldo) ou voucher de parceiro (item 16, preço único)
        def catalog_scope
          scope = MimoItem.unarchived
          return scope.where.not(tiers: []) unless MimoItem.column_names.include?("reward_kind")

          scope.where("mimo_items.tiers <> '[]'::jsonb OR mimo_items.reward_kind = 'voucher'")
        end

        def category_json(category)
          { id: category[:id], key: category[:key], name: category[:title], icon: category[:icon],
            position: category[:position], active: category[:active] }
        end

        def item_json(item, stats = nil)
          { id: item.id, name: item.name, icon: item.icon, description: item.description.to_s,
            position: item.position, active: item.active, featured: item.featured,
            category_id: MimoItem.categories(include_inactive: true).find { |c| c[:key] == item.category }&.dig(:id),
            tiers: item.tier_list,
            stats: stats || { sent_30d: 0, gmv_30d_cents: 0 } }.merge(voucher_json(item))
        end

        # Foto e voucher de parceiro (item 16)
        def voucher_json(item)
          out = { photo_url: item.photo_url, reward_kind: item.has_attribute?(:reward_kind) ? item.reward_kind : "balance" }
          return out unless item.voucher?

          out.merge(price_cents: item.price_cents, partner_id: item.partner_id, partner_name: item.partner&.name,
                    partner_payout_cents: item.partner_payout_cents, voucher_valid_days: item.voucher_valid_days,
                    redeem_instructions: item.redeem_instructions, max_quantity: item.max_quantity,
                    expiry_action: item.expiry_action, codes_source: item.codes_source,
                    stock_left: VoucherRules.stock_left(item), on_sale: item.voucher_on_sale?)
        end

        def settings_json
          s = AppConfig.mimo_settings
          s.except("service_fee_bp", "gateway_fee_bp").merge(
            "platform_fee_pct" => ((s["service_fee_bp"] - s["gateway_fee_bp"]) / 100.0).round(2),
            "gateway_fee_pct"  => (s["gateway_fee_bp"] / 100.0).round(2)
          )
        end

        # ── Catálogo: escrita ───────────────────────────────────────
        def apply_item!(item, created:)
          data = params.require(:item)
          attrs = {}
          attrs[:name]        = data[:name].to_s.strip if data.key?(:name)
          attrs[:icon]        = data[:icon].to_s.strip.presence || "🎁" if data.key?(:icon)
          attrs[:description] = data[:description].to_s if data.key?(:description)
          attrs[:active]      = ActiveModel::Type::Boolean.new.cast(data[:active]) == true if data.key?(:active)
          attrs[:featured]    = ActiveModel::Type::Boolean.new.cast(data[:featured]) == true if data.key?(:featured)
          if data.key?(:category_id)
            category = MimoItem.categories(include_inactive: true).find { |c| c[:id] == data[:category_id].to_i }
            return render(json: { error: "Categoria não encontrada." }, status: :unprocessable_entity) && true unless category

            attrs[:category] = category[:key]
          end

          voucher = data[:reward_kind].to_s == "voucher" || (!data.key?(:reward_kind) && item.voucher?)
          if data.key?(:reward_kind) || voucher
            return render(json: { error: "Rode o SQL da migration 20261229170000 (vouchers) no banco." }, status: :service_unavailable) && true if voucher && !VoucherRules.available?

            attrs[:reward_kind] = voucher ? "voucher" : "balance" if MimoItem.column_names.include?("reward_kind")
          end

          if voucher
            # Voucher: um preço só, parceiro, quanto ele recebe, validade, como retirar,
            # quantidade máxima, o que acontece se vencer e de onde vêm os códigos
            %i[partner_id partner_payout_cents voucher_valid_days max_quantity].each do |key|
              attrs[key] = data[key].presence&.to_i if data.key?(key)
            end
            attrs[:redeem_instructions] = data[:redeem_instructions].to_s.strip if data.key?(:redeem_instructions)
            attrs[:expiry_action] = data[:expiry_action].to_s if data.key?(:expiry_action)
            attrs[:codes_source] = data[:codes_source].to_s == "partner_list" ? "partner_list" : "geomatch" if data.key?(:codes_source)
            if data.key?(:price_cents)
              attrs[:price_cents] = data[:price_cents].to_i
              attrs[:receiver_value_cents] = receiver_value(attrs[:price_cents]) # se vencer e virar saldo
            end
            attrs[:tiers] = []
          elsif data.key?(:tiers)
            tiers = Array(data[:tiers]).map do |tier|
              tier = tier.respond_to?(:permit) ? tier.permit(:key, :label, :price_cents).to_h : tier.to_h
              { "key" => tier["key"].to_s, "label" => tier["label"].to_s.strip, "price_cents" => tier["price_cents"].to_i }
            end
            tiers = TIER_KEYS.filter_map { |key| tiers.find { |t| t["key"] == key } }
            prices = tiers.map { |t| t["price_cents"] }
            if tiers.size != TIER_KEYS.size
              return render(json: { error: "O mimo precisa dos 3 níveis: Simples, Especial e Premium." }, status: :unprocessable_entity) && true
            end
            unless prices.all?(&:positive?) && prices.each_cons(2).all? { |a, b| a < b }
              return render(json: { error: "Os preços precisam ser maiores que zero e subir: Simples < Especial < Premium." }, status: :unprocessable_entity) && true
            end

            attrs[:tiers] = tiers
            attrs[:price_cents] = prices.first
            attrs[:receiver_value_cents] = receiver_value(prices.first)
          elsif created
            return render(json: { error: "O mimo precisa dos 3 níveis: Simples, Especial e Premium." }, status: :unprocessable_entity) && true
          end

          # Foto (multipart item[photo]) — pelo Cloudinary; sem foto, o emoji
          photo = data[:photo]
          if photo.respond_to?(:content_type)
            unless photo.content_type.to_s.start_with?("image/") && photo.size <= 5.megabytes
              return render(json: { error: "Foto: envie uma imagem de até 5 MB." }, status: :unprocessable_entity) && true
            end

            item.photo.attach(photo)
          end
          item.photo.purge_later if ActiveModel::Type::Boolean.new.cast(data[:remove_photo]) && item.photo.attached?

          before = item.attributes.slice("name", "active", "tiers", "category")
          if item.update(attrs)
            audit!(created ? "mimo_item_created" : "mimo_item_updated", item, name: item.name, before: before, after: item.attributes.slice("name", "active", "tiers", "category"))
            if !created && attrs.key?(:tiers)
              old_prices = Array(before["tiers"]).map { |t| money_label(t["price_cents"]) }.join(" / ")
              new_prices = item.tier_list.map { |t| money_label(t[:price_cents]) }.join(" / ")
              alert_price_change!("Mimo #{item.name}", old_prices, new_prices)
            end
            render json: { item: item_json(item) }, status: (created ? :created : :ok)
          else
            render_errors(item)
          end
          true
        end

        def receiver_value(price_cents)
          MimoFeeCalculator.receiver_value_cents(price_cents)
        end

        def next_item_position
          MimoItem.maximum(:position).to_i + 1
        end

        def saved_categories
          Array(AppConfig.get("mimo_categories", [])).map { |row| row.to_h.stringify_keys }
        end

        # Grava a mudança de uma categoria (fixa ou criada) em AppConfig "mimo_categories"
        def upsert_category(category)
          rows = saved_categories
          row = rows.find { |r| r["key"] == category[:key] }
          unless row
            row = { "id" => category[:id], "key" => category[:key], "position" => category[:position], "active" => category[:active] }
            rows << row
          end
          yield row
          AppConfig.set("mimo_categories", rows)
        end

        def unique_category_key(name, taken)
          base = I18n.transliterate(name).downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_|_\z/, "").presence || "categoria"
          key = base
          index = 2
          while taken.include?(key)
            key = "#{base}_#{index}"
            index += 1
          end
          key
        end

        def settings_error(message)
          render json: { error: message }, status: :unprocessable_entity
        end

        # ── Envios ──────────────────────────────────────────────────
        def filter_status(scope, status)
          case status.to_s
          when "pending_payment" then scope.where(status: "pending")
          when "expired"         then scope.where(status: "failed")
          when "refunded"        then scope.where(status: "refunded")
          when "thanked"         then scope.completed.where.not(thanked_at: nil)
          when "claimed"         then scope.completed.where(receiver_id: nil).where.not(claimed_at: nil)
          when "delivered"       then scope.completed.where(thanked_at: nil)
          else scope
          end
        end

        def transaction_json(mimo)
          { id: mimo.id, created_at: mimo.created_at.iso8601,
            item: { name: mimo.custom? ? "Mimo personalizado" : mimo.mimo_item&.name, icon: mimo.custom? ? "✍️" : mimo.display_icon },
            tier: mimo.tier, label: mimo.display_label, amount_cents: mimo.price_cents,
            receiver_value_cents: mimo.receiver_value_cents, platform_fee_cents: mimo.platform_fee_cents,
            method: MimoAnalytics.method_of(mimo), status: MimoAnalytics.status_of(mimo),
            sender: user_lite(mimo.sender), receiver: user_lite(mimo.receiver),
            receiver_phone: mimo.receiver_phone.present? ? mask_phone(mimo.receiver_phone) : nil,
            message: nil, # a mensagem é privada entre as duas pessoas
            city: mimo.sender&.city }
        end

        def mask_phone(phone)
          digits = phone.to_s.gsub(/\D/, "")
          digits.size >= 4 ? "(••) •••••-#{digits[-4..]}" : "••••"
        end
      end
    end
  end
end
