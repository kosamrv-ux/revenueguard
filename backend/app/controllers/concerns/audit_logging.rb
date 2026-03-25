# frozen_string_literal: true

# AuditLogging concern — mixed into controllers that perform sensitive operations.
# Automatically logs sign-in, member management, and settings changes.
# Controllers include this module and call audit_* helpers explicitly where needed.
module AuditLogging
  extend ActiveSupport::Concern

  included do
    # Automatically attach audit context to every request
    around_action :with_audit_context
  end

  private

  def with_audit_context(&block)
    # Tag Sentry scope with audit context for correlation
    Sentry.configure_scope do |scope|
      scope.set_user(id: current_user&.id, email: current_user&.email)
      scope.set_tag(:org_id, Current.organization&.id)
      scope.set_tag(:request_id, request.request_id)
    end

    block.call
  end

  # Log when an admin changes organization settings.
  # Call after successful update: audit_settings_change(org, changed_params)
  def audit_settings_change(org, changed_params)
    changed_fields = changed_params.to_unsafe_h.keys
    AuditLogger.log_settings_change(
      org:            org,
      actor:          current_user,
      changed_fields: changed_fields
    )
  end

  # Log member addition with role context.
  def audit_member_added(org:, member:, role:)
    AuditLogger.log_member_added(org: org, actor: current_user, new_member: member, role: role)
  end

  # Log member removal.
  def audit_member_removed(org:, member:)
    AuditLogger.log_member_removed(org: org, actor: current_user, removed_member: member)
  end

  # Log anomaly threshold changes (security-relevant: affects alert suppression).
  def audit_threshold_change(org:, old_value:, new_value:)
    AuditLogger.log_anomaly_threshold_changed(
      org:           org,
      actor:         current_user,
      old_threshold: old_value,
      new_threshold: new_value
    )
  end

  # Log bulk data exports.
  def audit_bulk_export(resource_type:, record_count:)
    AuditLogger.log_bulk_export(
      org:           Current.organization,
      actor:         current_user,
      resource_type: resource_type,
      record_count:  record_count,
      request:       request
    )
  end
end
