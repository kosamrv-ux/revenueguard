# frozen_string_literal: true

# Phase 3 performance indexes — added after May 2026 profiling sessions.
#
# Top slow queries identified from pg_stat_statements (production replica):
#
# 1. Webhook delivery attempt lookups for consecutive-failure detection:
#      WHERE webhook_endpoint_id = X AND success = false ORDER BY attempted_at DESC LIMIT 3
#    → Add (webhook_endpoint_id, success, attempted_at DESC) index
#
# 2. Audit log queries filtered by action and date range (enterprise customers):
#      WHERE org_id = X AND action = 'update' AND created_at BETWEEN a AND b
#    → Add (org_id, action, created_at) index
#
# 3. API key authentication lookup by token_digest (hot path, every request):
#    → Already has unique index; add conditional index WHERE revoked_at IS NULL
#      so the authentication query only scans active keys.
#
# 4. Anomaly detection trend queries grouped by date:
#      WHERE org_id = X AND detected_at >= cutoff GROUP BY DATE(detected_at)
#    → Add (org_id, detected_at) with a partial on non-false-positives.
class AddPerformanceIndexesPhase3 < ActiveRecord::Migration[8.0]
  def change
    # 1. Webhook delivery: consecutive failure detection
    add_index :webhook_delivery_attempts,
              %i[webhook_endpoint_id success attempted_at],
              order: { attempted_at: :desc },
              name: "idx_wh_attempts_endpoint_success_time"

    # 2. Audit logs: org + action + date range
    add_index :audit_logs,
              %i[organization_id action created_at],
              name: "idx_audit_logs_org_action_created"

    # 3. API keys: active-only lookup (hot auth path)
    add_index :api_keys,
              :token_digest,
              where: "revoked_at IS NULL",
              name:  "idx_api_keys_digest_active",
              if_not_exists: true

    # 4. Anomaly detections: trend queries (non-false-positives)
    add_index :anomaly_detections,
              %i[organization_id detected_at],
              where: "false_positive = false",
              name:  "idx_anomalies_org_detected_not_fp"
  end
end
