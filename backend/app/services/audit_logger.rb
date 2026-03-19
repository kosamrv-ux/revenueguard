# frozen_string_literal: true

# AuditLogger records security-relevant operations to the audit_log table and
# to the structured application log for SIEM ingestion.
#
# Logged events:
#   - Authentication: sign_in, sign_out, token_refresh, password_reset
#   - Authorization: access_denied, role_changed, member_added, member_removed
#   - Data access: bulk_export, audit_report_generated, raw_payload_accessed
#   - Configuration: org_settings_changed, anomaly_threshold_changed, webhook_secret_rotated
#   - Security: rate_limit_exceeded, ip_blocklisted, suspicious_payload_detected
#
# Retention: audit logs are retained for 2 years (SOC 2 Type II requirement).
# They are never purged by PurgeRawPayloadsJob (different retention class).
#
# Sink strategy:
#   Primary:   PostgreSQL audit_logs table (queryable by compliance team)
#   Secondary: CloudWatch Logs /revenueguard/audit (SIEM integration via subscription filter)
module AuditLogger
  extend self

  # Core audit log entry.
  #
  # @param event    [String]  Dot-namespaced event name, e.g. "auth.sign_in"
  # @param actor    [User, nil]  The user performing the action (nil for system events)
  # @param resource [ActiveRecord::Base, nil]  The affected record
  # @param org      [Organization, nil]  The organization context
  # @param metadata [Hash]  Additional context (request IP, user agent, changed fields, etc.)
  # @param severity [Symbol]  :info, :warning, :critical
  def log(event:, actor: nil, resource: nil, org: nil, metadata: {}, severity: :info)
    org   ||= Current.organization
    actor ||= Current.user

    entry = build_entry(event, actor, resource, org, metadata, severity)

    write_to_database(entry)
    write_to_log(entry)

    entry
  rescue StandardError => e
    # Audit log failures must never break the primary operation.
    # Log the failure itself so it can be investigated.
    Rails.logger.error(
      event:   "audit_log_write_failed",
      error:   e.class.name,
      message: e.message,
      audit_event: event
    )
  end

  # Convenience methods for common events

  def log_sign_in(user:, request:, success:)
    log(
      event:    success ? "auth.sign_in.success" : "auth.sign_in.failed",
      actor:    user,
      severity: success ? :info : :warning,
      metadata: {
        ip:         request.remote_ip,
        user_agent: request.user_agent,
        success:    success
      }
    )
  end

  def log_member_added(org:, actor:, new_member:, role:)
    log(
      event:    "org.member_added",
      actor:    actor,
      resource: new_member,
      org:      org,
      severity: :info,
      metadata: { new_member_id: new_member.id, new_member_email: new_member.email, role: role }
    )
  end

  def log_member_removed(org:, actor:, removed_member:)
    log(
      event:    "org.member_removed",
      actor:    actor,
      resource: removed_member,
      org:      org,
      severity: :warning,
      metadata: { removed_member_id: removed_member.id, removed_member_email: removed_member.email }
    )
  end

  def log_role_changed(org:, actor:, target_user:, old_role:, new_role:)
    log(
      event:    "org.role_changed",
      actor:    actor,
      resource: target_user,
      org:      org,
      severity: :warning,
      metadata: {
        target_user_id: target_user.id,
        old_role:       old_role,
        new_role:       new_role
      }
    )
  end

  def log_bulk_export(org:, actor:, resource_type:, record_count:, request:)
    log(
      event:    "data.bulk_export",
      actor:    actor,
      org:      org,
      severity: :info,
      metadata: {
        resource_type: resource_type,
        record_count:  record_count,
        ip:            request.remote_ip,
        user_agent:    request.user_agent
      }
    )
  end

  def log_settings_change(org:, actor:, changed_fields:)
    log(
      event:    "org.settings_changed",
      actor:    actor,
      resource: org,
      org:      org,
      severity: :warning,
      metadata: { changed_fields: changed_fields }
    )
  end

  def log_anomaly_threshold_changed(org:, actor:, old_threshold:, new_threshold:)
    log(
      event:    "org.anomaly_threshold_changed",
      actor:    actor,
      resource: org,
      org:      org,
      severity: :warning,
      metadata: { old_threshold: old_threshold, new_threshold: new_threshold }
    )
  end

  def log_webhook_secret_rotated(org:, actor:, provider:)
    log(
      event:    "security.webhook_secret_rotated",
      actor:    actor,
      org:      org,
      severity: :info,
      metadata: { provider: provider }
    )
  end

  def log_access_denied(actor:, resource_type:, resource_id:, action:, request:)
    log(
      event:    "auth.access_denied",
      actor:    actor,
      severity: :warning,
      metadata: {
        resource_type: resource_type,
        resource_id:   resource_id,
        action:        action,
        ip:            request.remote_ip,
        user_agent:    request.user_agent
      }
    )
  end

  private

  def build_entry(event, actor, resource, org, metadata, severity)
    {
      event:         event,
      severity:      severity.to_s,
      actor_id:      actor&.id,
      actor_email:   actor&.email,
      org_id:        org&.id,
      org_slug:      org&.slug,
      resource_type: resource&.class&.name,
      resource_id:   resource&.id,
      request_id:    Current.request_id,
      metadata:      metadata,
      occurred_at:   Time.current
    }
  end

  def write_to_database(entry)
    AuditLog.create!(
      event:         entry[:event],
      severity:      entry[:severity],
      actor_id:      entry[:actor_id],
      organization_id: entry[:org_id],
      resource_type:  entry[:resource_type],
      resource_id:    entry[:resource_id]&.to_s,
      request_id:     entry[:request_id],
      metadata:       entry[:metadata],
      occurred_at:    entry[:occurred_at]
    )
  end

  def write_to_log(entry)
    log_method = entry[:severity] == "critical" ? :error : :info

    Rails.logger.public_send(log_method, entry.merge(log_type: "audit"))
  end
end
