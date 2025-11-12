# frozen_string_literal: true

class AnomalyDetection < ApplicationRecord
  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  belongs_to :organization
  belongs_to :revenue_stream, optional: true
  belongs_to :acknowledged_by, class_name: "User", optional: true, foreign_key: :acknowledged_by_id
  has_many   :alerts, dependent: :destroy

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :anomaly_type, presence: true,
                           inclusion: { in: %w[revenue_dip churn_spike billing_failure unexpected_surge mrr_drop] }
  validates :severity, presence: true, inclusion: { in: %w[critical high medium low] }
  validates :detected_at, presence: true

  validate :acknowledged_requires_acknowledger

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :unacknowledged, -> { where(acknowledged: false, false_positive: false) }
  scope :critical,       -> { where(severity: "critical") }
  scope :high_priority,  -> { where(severity: %w[critical high]) }
  scope :recent,         -> { order(detected_at: :desc) }
  scope :last_n_days,    ->(n) { where("detected_at >= ?", n.days.ago) }
  scope :not_false_positives, -> { where(false_positive: false) }

  # ---------------------------------------------------------------
  # State machine (manual — no gem dependency)
  # ---------------------------------------------------------------

  def acknowledge!(user:, notes: nil)
    raise ArgumentError, "already acknowledged" if acknowledged?

    update!(
      acknowledged: true,
      acknowledged_by: user,
      acknowledged_at: Time.current,
      notes: notes
    )
  end

  def mark_false_positive!(user:, notes: nil)
    update!(
      false_positive: true,
      acknowledged: true,
      acknowledged_by: user,
      acknowledged_at: Time.current,
      notes: notes
    )
  end

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def deviation_description
    return "N/A" if deviation_pct.nil?

    direction = deviation_pct.negative? ? "below" : "above"
    "#{deviation_pct.abs.round(1)}% #{direction} expected"
  end

  def critical?
    severity == "critical"
  end

  def needs_immediate_attention?
    critical? && !acknowledged? && !false_positive?
  end

  private

  def acknowledged_requires_acknowledger
    return unless acknowledged? && acknowledged_by_id.nil?

    errors.add(:acknowledged_by, "must be set when acknowledging an anomaly")
  end
end
