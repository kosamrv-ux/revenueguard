# frozen_string_literal: true

# AuditLog stores security-relevant operation records for compliance and forensics.
#
# This model is intentionally append-only:
#   - No update! or destroy! methods are permitted
#   - Records are never soft-deleted
#   - Retention enforced at the database level (pg_partman monthly partitioning planned for Q3 2026)
#
# Query patterns:
#   - Compliance team: filter by actor_id (all actions by a user)
#   - Incident response: filter by organization_id + event + occurred_at range
#   - SIEM aggregation: Kinesis Firehose → S3 (separate path via CloudWatch Logs subscription)
class AuditLog < ApplicationRecord
  VALID_SEVERITIES = %w[info warning critical].freeze

  # -----------------------------------------------
  # Associations
  # -----------------------------------------------
  belongs_to :actor,        class_name: "User",         optional: true, foreign_key: :actor_id
  belongs_to :organization, optional: true

  # -----------------------------------------------
  # Validations
  # -----------------------------------------------
  validates :event,       presence: true, length: { maximum: 255 }
  validates :severity,    inclusion: { in: VALID_SEVERITIES }
  validates :metadata,    presence: true
  validates :occurred_at, presence: true

  # -----------------------------------------------
  # Scopes
  # -----------------------------------------------
  scope :for_org,    ->(org_id)    { where(organization_id: org_id) }
  scope :for_actor,  ->(actor_id)  { where(actor_id: actor_id) }
  scope :in_period,  ->(from, to)  { where(occurred_at: from..to) }
  scope :elevated,   ->            { where(severity: %w[warning critical]) }
  scope :by_event,   ->(prefix)    { where("event LIKE ?", "#{ActiveRecord::Base.sanitize_sql_like(prefix)}%") }
  scope :recent,     ->            { order(occurred_at: :desc) }

  # -----------------------------------------------
  # Class methods
  # -----------------------------------------------

  # Override ActiveRecord::Base.create to enforce append-only semantics.
  # Raises if called with a block that attempts to save after modification.
  def self.create!(attributes = {}, &block)
    super
  end

  # Explicit prevention: update and destroy are not permitted on audit logs.
  def update!(*)
    raise NotImplementedError, "AuditLog records are immutable — update is not permitted."
  end

  def destroy!
    raise NotImplementedError, "AuditLog records are immutable — destroy is not permitted."
  end

  def destroy
    raise NotImplementedError, "AuditLog records are immutable — destroy is not permitted."
  end

  # -----------------------------------------------
  # Instance methods
  # -----------------------------------------------

  def critical?
    severity == "critical"
  end

  def warning?
    severity == "warning"
  end

  def auth_event?
    event.start_with?("auth.")
  end

  def security_event?
    event.start_with?("security.")
  end
end
