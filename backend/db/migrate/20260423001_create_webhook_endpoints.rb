# frozen_string_literal: true

class CreateWebhookEndpoints < ActiveRecord::Migration[8.0]
  def change
    create_table :webhook_endpoints do |t|
      t.references :organization, null: false, foreign_key: true
      t.string  :url,            null: false, limit: 2048
      t.text    :event_types,    null: false, array: true, default: []
      t.string  :signing_secret, null: false
      t.string  :description,    limit: 300
      t.datetime :disabled_at

      t.timestamps
    end

    create_table :webhook_delivery_attempts do |t|
      t.references :webhook_endpoint, null: false, foreign_key: true
      t.string  :event_type,    null: false
      t.boolean :success,       null: false, default: false
      t.integer :http_status
      t.text    :error_message
      t.datetime :attempted_at, null: false

      t.timestamps
    end

    add_index :webhook_endpoints, %i[organization_id disabled_at],
              name: "idx_webhook_endpoints_org_active"
    add_index :webhook_delivery_attempts, %i[webhook_endpoint_id attempted_at],
              name: "idx_wh_attempts_endpoint_time"
    add_index :webhook_delivery_attempts, %i[webhook_endpoint_id success],
              name: "idx_wh_attempts_endpoint_success"
  end
end
