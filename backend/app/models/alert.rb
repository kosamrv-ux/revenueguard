# frozen_string_literal: true

class Alert < ApplicationRecord
  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  belongs_to :organization
  belongs_to :anomaly_detection, optional: true
  belongs_to :resolved_by, class_name: "User", optional: true, foreign_key: :resolved_by_id

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :channel,   presence: true, inclusion: { in: %w[email slack pagerduty] }
  validates :recipient, presence: true, length: { maximum: 500 }
  validates :status,    inclusion: { in: %w[pending dispatched failed resolved] }

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :pending,    -> { where(status: "pending") }
  scope :dispatched, -> { where(status: "dispatched") }
  scope :failed,     -> { where(status: "failed") }
  scope :resolved,   -> { where(status: "resolved") }
  scope :retryable,  -> { failed.where("retry_count < ?", MAX_RETRIES) }
  scope :recent,     -> { order(created_at: :desc) }

  # ---------------------------------------------------------------
  # Constants
  # ---------------------------------------------------------------
  MAX_RETRIES = 3

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def dispatch!
    update!(status: "dispatched", dispatched_at: Time.current)
  end

  def fail!(error_message)
    update!(
      status: retry_count >= MAX_RETRIES ? "failed" : "pending",
      error_message: error_message,
      retry_count: retry_count + 1
    )
  end

  def resolve!(user)
    update!(
      status: "resolved",
      resolved_at: Time.current,
      resolved_by: user
    )
  end

  def pending?
    status == "pending"
  end

  def dispatched?
    status == "dispatched"
  end

  def retryable?
    status == "failed" && retry_count < MAX_RETRIES
  end
end
