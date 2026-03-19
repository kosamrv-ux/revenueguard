# frozen_string_literal: true

# Creates the audit_logs table for security-relevant operation tracking.
# Retention: 2 years (SOC 2 Type II requirement).
# This table is excluded from PurgeRawPayloadsJob — records are immutable.
#
# Index strategy:
#   - actor_id:       Compliance queries — "all actions by user X"
#   - org_id + event: Org-scoped audit trail filtering (most common query pattern)
#   - occurred_at:    Time range queries from the compliance dashboard
#   - severity:       Partial index on critical/warning events for alerting queries
class CreateAuditLogs < ActiveRecord::Migration[8.0]
  def change
    create_table :audit_logs, id: :uuid do |t|
      t.string     :event,           null: false
      t.string     :severity,        null: false, default: "info"
      t.bigint     :actor_id
      t.bigint     :organization_id
      t.string     :resource_type
      t.string     :resource_id
      t.string     :request_id
      t.jsonb      :metadata,        null: false, default: {}
      t.datetime   :occurred_at,     null: false

      t.timestamps
    end

    add_index :audit_logs, :actor_id
    add_index :audit_logs, %i[organization_id event],
      name: "idx_audit_logs_org_event"
    add_index :audit_logs, :occurred_at,
      order: { occurred_at: :desc }
    add_index :audit_logs, :severity,
      where: "severity IN ('warning', 'critical')",
      name: "idx_audit_logs_elevated_severity"
    add_index :audit_logs, :request_id,
      where: "request_id IS NOT NULL",
      name: "idx_audit_logs_request_id"

    # GIN index for querying inside the metadata JSONB
    add_index :audit_logs, :metadata, using: :gin, name: "idx_audit_logs_metadata_gin"
  end
end
