# frozen_string_literal: true

# AuditTrail — records every create/update/destroy action on tenant resources
# to the audit_logs table. Included in ApplicationController; specific
# controllers opt in per resource type.
#
# Usage in a controller:
#   audit_trail resource: :billing_record, only: %i[create update destroy]
#
# The concern hooks into after_action to capture the response status and
# only records successful mutations (2xx responses). The changes_json column
# stores the AR dirty-attribute diff for updates.
module AuditTrait
  extend ActiveSupport::Concern

  included do
    class_attribute :_audit_trail_config, default: nil
  end

  class_methods do
    # @param resource [Symbol]  name of the ivar holding the AR record (e.g. :billing_record)
    # @param only     [Array]   controller actions to audit
    def audit_trail(resource:, only: %i[create update destroy])
      self._audit_trail_config = { resource:, only: only.map(&:to_sym) }

      after_action only: only do
        record_audit_event
      end
    end
  end

  private

  def record_audit_event
    config = self._audit_trail_config
    return unless config
    return unless response.successful?

    action = action_name.to_sym
    return unless config[:only].include?(action)

    resource = instance_variable_get("@#{config[:resource]}")
    return unless resource

    AuditLog.create!(
      organization:  current_organization,
      actor_id:      current_user&.id,
      actor_email:   current_user&.email,
      action:        action.to_s,
      resource_type: resource.class.name,
      resource_id:   resource.id,
      changes_json:  resource.saved_changes.to_json,
      ip_address:    request.remote_ip,
      user_agent:    request.user_agent&.truncate(500)
    )
  rescue => e
    # Audit log failure must never break the primary request
    Rails.logger.error(
      event:  "audit_log_write_failed",
      error:  e.message,
      action: action_name
    )
  end
end
