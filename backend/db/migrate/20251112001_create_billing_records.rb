# frozen_string_literal: true

class CreateBillingRecords < ActiveRecord::Migration[8.0]
  def change
    create_table :billing_records do |t|
      t.references :organization,    null: false, foreign_key: { on_delete: :cascade }
      t.references :revenue_stream,  null: true,  foreign_key: { on_delete: :nullify }

      # Provider identity
      t.string  :external_event_id,   null: false
      t.string  :provider,            null: false  # stripe, chargebee
      t.string  :event_type,          null: false  # invoice.paid, subscription.deleted, etc.

      # Financial data
      t.integer :amount_cents,         null: false  # stored in minor currency unit
      t.string  :currency,             null: false, default: "USD", limit: 3

      # Provider references
      t.string  :customer_id
      t.string  :subscription_id
      t.string  :invoice_id
      t.string  :product_id
      t.string  :plan_id

      # Billing period
      t.datetime :billing_period_start
      t.datetime :billing_period_end

      # Timestamps
      t.datetime :event_occurred_at, null: false
      t.datetime :received_at,       null: false, default: -> { "CURRENT_TIMESTAMP" }

      # Metadata
      t.jsonb   :metadata,    null: false, default: {}
      t.jsonb   :raw_payload               # purged after 90 days via background job

      t.boolean :processed,   null: false, default: false

      t.timestamps null: false
    end

    # Deduplication: external_event_id is unique per org per provider
    add_index :billing_records, %i[organization_id external_event_id provider],
      unique: true, name: "idx_billing_records_dedup"

    add_index :billing_records, %i[organization_id revenue_stream_id],
      name: "idx_billing_records_org_stream"

    add_index :billing_records, :event_occurred_at,
      order: { event_occurred_at: :desc }

    add_index :billing_records, %i[organization_id customer_id],
      name: "idx_billing_records_customer"

    add_index :billing_records, :subscription_id

    add_index :billing_records, %i[organization_id processed],
      where: "processed = FALSE", name: "idx_billing_records_unprocessed"
  end
end
