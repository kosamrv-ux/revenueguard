# frozen_string_literal: true

class CreateAnomalyDetections < ActiveRecord::Migration[8.0]
  def change
    create_table :anomaly_detections do |t|
      t.references :organization,   null: false, foreign_key: { on_delete: :cascade }
      t.references :revenue_stream, null: true,  foreign_key: { on_delete: :nullify }

      # Classification
      t.string :anomaly_type, null: false  # revenue_dip, churn_spike, billing_failure, unexpected_surge
      t.string :severity,     null: false  # critical, high, medium, low

      # Statistical scores
      t.decimal :z_score,        precision: 8, scale: 4
      t.decimal :iqr_score,      precision: 8, scale: 4
      t.decimal :expected_value, precision: 20, scale: 6
      t.decimal :observed_value, precision: 20, scale: 6
      t.decimal :deviation_pct,  precision: 8, scale: 4
      t.string  :detection_window              # 1h, 1d, 7d
      t.string  :detector_version              # ML model version

      # Related records
      t.bigint  :related_record_ids, array: true, default: []

      # Acknowledgment
      t.boolean  :acknowledged,      null: false, default: false
      t.bigint   :acknowledged_by_id
      t.datetime :acknowledged_at
      t.boolean  :false_positive,    null: false, default: false
      t.text     :notes

      t.datetime :detected_at, null: false, default: -> { "CURRENT_TIMESTAMP" }

      t.timestamps null: false
    end

    add_foreign_key :anomaly_detections, :users, column: :acknowledged_by_id, on_delete: :nullify

    add_index :anomaly_detections, :organization_id
    add_index :anomaly_detections, :detected_at, order: { detected_at: :desc }
    add_index :anomaly_detections, %i[organization_id severity acknowledged],
      name: "idx_anomaly_detections_severity_ack"
  end
end
