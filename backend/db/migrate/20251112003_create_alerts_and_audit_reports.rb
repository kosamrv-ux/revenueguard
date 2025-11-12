# frozen_string_literal: true

class CreateAlertsAndAuditReports < ActiveRecord::Migration[8.0]
  def change
    # -----------------------------------------------------------------
    # alerts
    # -----------------------------------------------------------------
    create_table :alerts do |t|
      t.references :organization,      null: false, foreign_key: { on_delete: :cascade }
      t.references :anomaly_detection, null: true,  foreign_key: { on_delete: :cascade }

      t.string :channel,   null: false  # email, slack, pagerduty
      t.string :recipient, null: false, limit: 500
      t.string :subject,   limit: 500

      t.string   :status,          null: false, default: "pending"  # pending, dispatched, failed, resolved
      t.datetime :dispatched_at
      t.datetime :resolved_at
      t.bigint   :resolved_by_id
      t.uuid     :correlation_id,  null: false, default: -> { "gen_random_uuid()" }
      t.text     :error_message
      t.integer  :retry_count,     null: false, default: 0

      t.timestamps null: false
    end

    add_foreign_key :alerts, :users, column: :resolved_by_id, on_delete: :nullify
    add_index :alerts, :organization_id
    add_index :alerts, %i[status organization_id]
    add_index :alerts, :anomaly_detection_id
    add_index :alerts, :correlation_id, unique: true

    # -----------------------------------------------------------------
    # audit_reports
    # -----------------------------------------------------------------
    create_table :audit_reports do |t|
      t.references :organization,   null: false, foreign_key: { on_delete: :cascade }
      t.references :revenue_stream, null: true,  foreign_key: { on_delete: :nullify }
      t.bigint     :requested_by_id

      t.string :report_type, null: false  # billing_accuracy, churn_attribution, mrr_reconciliation
      t.string :status,      null: false, default: "pending"

      t.date  :period_start, null: false
      t.date  :period_end,   null: false

      # Financial summary
      t.bigint  :total_billed_cents
      t.bigint  :total_expected_cents
      t.bigint  :discrepancy_cents
      t.decimal :discrepancy_pct, precision: 8, scale: 4

      t.integer :findings_count, null: false, default: 0
      t.jsonb   :findings,       null: false, default: []

      t.string  :report_url, limit: 1000  # S3 presigned URL
      t.datetime :completed_at
      t.text     :error_message

      t.timestamps null: false
    end

    add_foreign_key :audit_reports, :users, column: :requested_by_id, on_delete: :nullify
    add_index :audit_reports, :organization_id
    add_index :audit_reports, %i[status organization_id]
  end
end
