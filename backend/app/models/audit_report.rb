# frozen_string_literal: true

class AuditReport < ApplicationRecord
  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  belongs_to :organization
  belongs_to :revenue_stream, optional: true
  belongs_to :requested_by,   class_name: "User", optional: true, foreign_key: :requested_by_id

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :report_type,  presence: true,
                           inclusion: { in: %w[billing_accuracy churn_attribution mrr_reconciliation] }
  validates :status,       inclusion: { in: %w[pending processing completed failed] }
  validates :period_start, :period_end, presence: true
  validate  :period_end_after_period_start
  validate  :period_not_in_future

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :completed,  -> { where(status: "completed") }
  scope :pending,    -> { where(status: "pending") }
  scope :processing, -> { where(status: "processing") }
  scope :recent,     -> { order(created_at: :desc) }

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def mark_processing!
    update!(status: "processing")
  end

  def complete!(results)
    update!(
      status: "completed",
      completed_at: Time.current,
      total_billed_cents: results[:total_billed_cents],
      total_expected_cents: results[:total_expected_cents],
      discrepancy_cents: results[:discrepancy_cents],
      discrepancy_pct: results[:discrepancy_pct],
      findings_count: results[:findings].length,
      findings: results[:findings],
      report_url: results[:report_url]
    )
  end

  def fail!(message)
    update!(status: "failed", error_message: message)
  end

  def discrepancy_within_tolerance?(tolerance_pct: 2.0)
    return true if discrepancy_pct.nil?

    discrepancy_pct.abs <= tolerance_pct
  end

  def pending?
    status == "pending"
  end

  def completed?
    status == "completed"
  end

  private

  def period_end_after_period_start
    return unless period_start && period_end
    return if period_end >= period_start

    errors.add(:period_end, "must be on or after period_start")
  end

  def period_not_in_future
    return unless period_start
    return unless period_start > Date.current

    errors.add(:period_start, "cannot be in the future")
  end
end
