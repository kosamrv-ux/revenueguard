# frozen_string_literal: true

class CreateOrganizations < ActiveRecord::Migration[8.0]
  def change
    create_table :organizations do |t|
      t.string  :name,                  null: false
      t.string  :slug,                  null: false
      t.string  :plan,                  null: false, default: "starter"
      t.string  :billing_email,         null: false
      t.string  :stripe_customer_id
      t.string  :chargebee_customer_id
      t.decimal :anomaly_threshold,     null: false, default: 2.50, precision: 5, scale: 2
      t.string  :timezone,              null: false, default: "UTC"
      t.jsonb   :settings,              null: false, default: {}
      t.string  :status,                null: false, default: "active"
      t.datetime :trial_ends_at
      t.timestamps null: false
    end

    add_index :organizations, :slug,   unique: true
    add_index :organizations, :status
    add_index :organizations, :stripe_customer_id,    where: "stripe_customer_id IS NOT NULL"
    add_index :organizations, :chargebee_customer_id, where: "chargebee_customer_id IS NOT NULL"
  end
end
