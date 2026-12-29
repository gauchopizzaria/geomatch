# Código mandado pela loja parceira para um voucher (item 16). Cada um vai para um voucher só.
class PartnerCode < ApplicationRecord
  belongs_to :partner
  belongs_to :mimo_item
  belongs_to :voucher, optional: true

  scope :free, -> { where(voucher_id: nil) }
end
