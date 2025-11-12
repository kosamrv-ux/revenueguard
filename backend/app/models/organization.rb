# frozen_string_literal: true

class Organization < ApplicationRecord
  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :revenue_streams, dependent: :destroy
  has_many :billing_records, dependent: :destroy
  has_many :anomaly_detections, dependent: :destroy
  has_many :alerts, dependent: :destroy
  has_many :audit_reports, dependent: :destroy

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :name,           presence: true, length: { maximum: 255 }
  validates :slug,           presence: true, uniqueness: { case_sensitive: false },
                             format: { with: /\A[a-z0-9\-]+\z/, message: "only lowercase letters, numbers, and hyphens" },
                             length: { maximum: 100 }
  validates :plan,           presence: true, inclusion: { in: %w[starter growth enterprise] }
  validates :billing_email,  presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :anomaly_threshold, numericality: { greater_than: 0, less_than_or_equal_to: 10 }
  validates :status,         inclusion: { in: %w[active suspended churned] }

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :active,     -> { where(status: "active") }
  scope :on_trial,   -> { active.where("trial_ends_at > ?", Time.current) }
  scope :enterprise, -> { where(plan: "enterprise") }

  # ---------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------
  before_validation :normalize_slug, on: :create

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def primary_revenue_stream
    revenue_streams.find_by(is_primary: true)
  end

  def trial_active?
    trial_ends_at.present? && trial_ends_at > Time.current
  end

  def days_remaining_in_trial
    return 0 unless trial_active?

    (trial_ends_at.to_date - Date.current).to_i
  end

  def active?
    status == "active"
  end

  def member?(user)
    memberships.exists?(user: user)
  end

  def member_role(user)
    memberships.find_by(user: user)&.role
  end

  def owner?(user)
    member_role(user) == "owner"
  end

  def stripe_configured?
    stripe_customer_id.present?
  end

  def chargebee_configured?
    chargebee_customer_id.present?
  end

  private

  def normalize_slug
    self.slug = name.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "") if slug.blank?
  end
end
