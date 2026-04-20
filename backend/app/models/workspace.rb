# frozen_string_literal: true

# Workspace — a named environment within an Organization (e.g. Production,
# Staging, Sandbox). Resources such as RevenueStream and BillingRecord belong
# to a Workspace, which in turn belongs to an Organization. This allows large
# enterprise customers to segregate data by business unit or environment
# without creating separate organizations.
class Workspace < ApplicationRecord
  belongs_to :organization

  has_many :revenue_streams,    dependent: :restrict_with_error
  has_many :billing_records,    dependent: :restrict_with_error
  has_many :anomaly_detections, dependent: :restrict_with_error
  has_many :alerts,             dependent: :restrict_with_error

  validates :name,  presence: true, length: { maximum: 80 }
  validates :slug,  presence: true,
                    uniqueness: { scope: :organization_id },
                    format: { with: /\A[a-z0-9-]+\z/, message: "lowercase alphanumeric and hyphens only" }

  before_validation :derive_slug, if: -> { slug.blank? && name.present? }

  scope :active,   -> { where(archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }

  def archive!
    update!(archived_at: Time.current)
  end

  def active?
    archived_at.nil?
  end

  private

  def derive_slug
    self.slug = name.downcase.gsub(/[^a-z0-9]+/, "-").delete_prefix("-").delete_suffix("-")
  end
end
