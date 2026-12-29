module Api
  module V1
    module Admin
      # "Parceiros e vouchers" (item 16 do painel do ADM 2), no grupo Receita.
      #   GET   /api/v1/admin/vouchers                        → ligado?, parceiros, vouchers, o que falta pagar
      #   POST  /api/v1/admin/vouchers/partners               → cadastra parceiro
      #   PATCH /api/v1/admin/vouchers/partners/:id           → muda (nome, tipo, cidade, contato, situação)
      #   POST  /api/v1/admin/vouchers/partners/:id/access    → código de acesso novo da página /loja (mostrado uma vez)
      #   POST  /api/v1/admin/vouchers/partners/:id/codes     → lista de códigos da loja para um mimo
      #   POST  /api/v1/admin/vouchers/partners/:id/pay       → marca retirados como pagos (só dono e financeiro)
      #   PATCH /api/v1/admin/vouchers/settings               → liga/desliga (só o dono, depois dos Termos)
      class VouchersController < BaseController
        before_action :require_tables!
        before_action :set_partner, only: %i[update_partner access codes pay]

        def index
          partners = Partner.order(:name).to_a
          owed = Voucher.owed.group(:partner_id).sum(:partner_payout_cents)
          counts = Voucher.group(:partner_id, :status).count
          vouchers = Voucher.includes(:mimo_item, :partner, :receiver).order(created_at: :desc).limit(200)
          render json: {
            enabled: VoucherRules.enabled?, can_pay: can_pay?,
            totals: VoucherRules.reconciliation,
            partners: partners.map { |p| partner_json(p, owed[p.id].to_i, counts) },
            vouchers: vouchers.map { |v| voucher_json(v) },
            items: MimoItem.unarchived.where(reward_kind: "voucher").map { |i| { id: i.id, name: i.name, partner_id: i.partner_id, codes_source: i.codes_source, stock_left: VoucherRules.stock_left(i) } },
            statuses: Voucher::STATUS_LABELS, kinds: %w[bar restaurante loja perfumaria floricultura outro]
          }
        end

        def create_partner
          partner = Partner.new(partner_params)
          if partner.save
            audit!("partner_created", partner, nome: partner.name)
            render json: { partner: partner_json(partner, 0, {}) }, status: :created
          else
            render_errors(partner)
          end
        end

        def update_partner
          if @partner.update(partner_params)
            audit!("partner_updated", @partner, nome: @partner.name, mudancas: @partner.saved_changes.except("updated_at"))
            render json: { partner: partner_json(@partner, @partner.owed_cents, {}) }
          else
            render_errors(@partner)
          end
        end

        def access
          return forbidden_pay unless can_pay?

          code = @partner.rotate_access_code!
          audit!("partner_access_rotated", @partner, nome: @partner.name)
          render json: { access_code: code, url: "#{base_url}/loja" }
        end

        def codes
          item = MimoItem.where(reward_kind: "voucher", partner_id: @partner.id).find(params[:mimo_item_id])
          list = params[:codes].to_s.split(/[\s,;]+/).map { |c| Voucher.normalize(c) }.reject(&:blank?).uniq
          return render(json: { error: "Cole os códigos, um por linha." }, status: :unprocessable_entity) if list.empty?
          return render(json: { error: "Até 5.000 códigos por vez." }, status: :unprocessable_entity) if list.size > 5000

          existing = PartnerCode.where(mimo_item_id: item.id, code: list).pluck(:code)
          now = Time.current
          rows = (list - existing).map { |code| { partner_id: @partner.id, mimo_item_id: item.id, code: code, created_at: now, updated_at: now } }
          PartnerCode.insert_all(rows) if rows.any?
          audit!("partner_codes_imported", @partner, nome: @partner.name, mimo: item.name, novos: rows.size, repetidos: existing.size)
          render json: { added: rows.size, duplicates: existing.size, stock_left: VoucherRules.stock_left(item) }
        rescue ActiveRecord::RecordNotFound
          render json: { error: "Mimo de voucher deste parceiro não encontrado." }, status: :not_found
        end

        def pay
          return forbidden_pay unless can_pay?

          ids = Array(params[:voucher_ids]).presence || @partner.vouchers.owed.pluck(:id)
          result = VoucherRules.mark_paid!(partner: @partner, voucher_ids: ids, admin: current_api_user, reference: params[:reference])
          audit!("partner_paid", @partner, nome: @partner.name, vouchers: result[:count], valor: money_label(result[:cents]), referencia: params[:reference].to_s.first(120))
          render json: result
        rescue VoucherRules::Error => e
          render json: { error: e.message }, status: :unprocessable_entity
        end

        # Ligar só depois de mudar os Termos (9.1 e 9.2): só o dono, com a confirmação
        def settings
          require_owner!
          return if performed?

          on = ActiveModel::Type::Boolean.new.cast(params[:enabled]) == true
          if on && ActiveModel::Type::Boolean.new.cast(params[:terms_updated]) != true
            return render(json: { error: "Antes de ligar, confirme que os Termos (itens 9.1 e 9.2) já foram mudados." }, status: :unprocessable_entity)
          end

          AppConfig.set("vouchers_enabled", on)
          audit!("vouchers_toggled", 0, ligado: on)
          render json: { enabled: VoucherRules.enabled? }
        end

        private

        def require_tables!
          return if VoucherRules.available?

          render json: { error: "Rode o SQL da migration 20261229170000 (vouchers) no banco." }, status: :service_unavailable
        end

        def set_partner
          @partner = Partner.find(params[:id])
        rescue ActiveRecord::RecordNotFound
          render json: { error: "Parceiro não encontrado." }, status: :not_found
        end

        def can_pay? = AdminRoles.role_of(current_api_user).in?(%w[owner finance])

        def forbidden_pay
          render json: { error: "Só o dono e o financeiro." }, status: :forbidden
        end

        def partner_params
          params.require(:partner).permit(:name, :kind, :city, :contact, :status).to_h
        end

        def base_url = (ENV["APP_BASE_URL"].presence || request.base_url).delete_suffix("/")

        def partner_json(partner, owed_cents, counts)
          by_status = Voucher::STATUSES.index_with { |s| counts[[ partner.id, s ]].to_i }
          { id: partner.id, name: partner.name, kind: partner.kind, city: partner.city, contact: partner.contact,
            status: partner.status, has_access: partner.access_code_digest.present?, owed_cents: owed_cents, counts: by_status }
        end

        def voucher_json(voucher)
          { id: voucher.id, code_tail: voucher.code.last(4), product: voucher.mimo_item&.name, partner: voucher.partner&.name,
            partner_id: voucher.partner_id, receiver: voucher.receiver&.display_name, status: voucher.status,
            status_label: voucher.status_label, payout_cents: voucher.partner_payout_cents, created_at: voucher.created_at,
            expires_at: voucher.expires_at, redeemed_at: voucher.redeemed_at, partner_paid_at: voucher.partner_paid_at }
        end
      end
    end
  end
end
