# frozen_string_literal: true

# ChurnRiskScore stores pre-computed per-customer churn risk scores.
# Records are upserted by ComputeChurnRiskAllOrgsJob and ChurnRiskCalculator.
#
# This model replaces the on-demand computation pattern where every API request
# to /churn_risks re-ran the full scoring algorithm across all customers.
class ChurnRiskScore < ApplicationRecord
  VALID_RISK_TIERS = %w[low medium high critical].freeze

  # -----------------------------------------------
  # Associations
  # -----------------------------------------------
  belongs_to :organization

  # -----------------------------------------------
  # Validations
  # -----------------------------------------------
  validates :customer_id,   presence: true
  validates :score,         presence: true,
                            numericality: { greater_than_or_equal_to: 0.0, less_than_or_equal_to: 1.0 }
  validates :risk_tier,     inclusion: { in: VALID_RISK_TIERS }
  validates :computed_at,   presence: true
  validates :customer_id,   uniqueness: { scope: :organization_id }

  # -----------------------------------------------
  # Scopes
  # -----------------------------------------------
  scope :high_risk,   -> { where(risk_tier: %w[high critical]).order(score: :desc) }
  scope :stale,       -> { where("computed_at < ?", 24.hours.ago) }
  scope :for_tier,    ->(tier) { where(risk_tier: tier) }
  scope :ranked,      -> { order(score: :desc) }

  # -----------------------------------------------
  # Instance methods
  # -----------------------------------------------

  def stale?
    computed_at < 24.hours.ago
  end

  def at_risk?
    risk_tier.in?(%w[high critical])
  end
end
