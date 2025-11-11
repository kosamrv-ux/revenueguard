# frozen_string_literal: true

class CreateRevenueStreams < ActiveRecord::Migration[8.0]
  def change
    create_table :revenue_streams do |t|
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }
      t.string  :name,                null: false
      t.text    :description
      t.string  :provider,            null: false  # stripe, chargebee, manual
      t.text    :provider_product_ids, array: true, default: []
      t.string  :currency,            null: false, default: "USD", limit: 3
      t.boolean :is_primary,          null: false, default: false
      t.jsonb   :alert_policy,        null: false, default: {}
      t.string  :status,              null: false, default: "active"
      t.timestamps null: false
    end

    add_index :revenue_streams, :organization_id
    add_index :revenue_streams, :provider
    # Partial unique index: at most one primary stream per org
    add_index :revenue_streams, :organization_id, unique: true,
      name: "idx_revenue_streams_one_primary",
      where: "is_primary = TRUE"
  end
end
