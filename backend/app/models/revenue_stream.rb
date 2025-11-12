# frozen_string_literal: true

class RevenueStream < ApplicationRecord
  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  belongs_to :organization
  has_many :billing_records,    dependent: :nullify
  has_many :anomaly_detections, dependent: :nullify
  has_many :audit_reports,      dependent: :nullify

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :name,     presence: true, length: { maximum: 255 }
  validates :provider, presence: true, inclusion: { in: %w[stripe chargebee manual] }
  validates :currency, presence: true, length: { is: 3 },
                       format: { with: /\A[A-Z]{3}\z/, message: "must be a 3-letter ISO 4217 currency code" }
  validates :status,   inclusion: { in: %w[active inactive archived] }
  validates :is_primary, uniqueness: { scope: :organization_id, message: "stream already exists for this organization" },
                         if: :is_primary?

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :active,    -> { where(status: "active") }
  scope :primary,   -> { where(is_primary: true) }
  scope :for_provider, ->(provider) { where(provider: provider) }

  # ---------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------
  before_save :normalize_product_ids

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def matches_product?(product_id)
    provider_product_ids.empty? || provider_product_ids.include?(product_id.to_s)
  end

  def alert_policy_for(metric)
    alert_policy.fetch(metric.to_s, {})
  end

  def alert_threshold_for(metric)
    alert_policy_for(metric).fetch("threshold", organization.anomaly_threshold)
  end

  def archived?
    status == "archived"
  end

  private

  def normalize_product_ids
    self.provider_product_ids = provider_product_ids.map(&:strip).uniq.compact
  end
end
