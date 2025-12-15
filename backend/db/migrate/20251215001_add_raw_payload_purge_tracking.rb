# frozen_string_literal: true

# Adds a column to track when raw_payload was purged for audit purposes.
class AddRawPayloadPurgeTracking < ActiveRecord::Migration[8.0]
  def change
    add_column :billing_records, :raw_payload_purged_at, :datetime
    add_index  :billing_records, :raw_payload_purged_at,
      where: "raw_payload_purged_at IS NOT NULL",
      name: "idx_billing_records_payload_purged"
  end
end
