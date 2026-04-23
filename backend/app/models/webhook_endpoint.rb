# frozen_string_literal: true

# WebhookEndpoint — an externally-owned HTTPS URL that RevenueGuard delivers
# events to. Each endpoint belongs to an Organization and can subscribe to a
# subset of event types.
#
# Delivery mechanics live in WebhookDeliveryJob; this model stores config only.
class WebhookEndpoint < ApplicationRecord
  belongs_to :organization

  SUPPORTED_EVENTS = %w[
    anomaly.detected
    anomaly.acknowledged
    anomaly.false_positive
    alert.created
    alert.resolved
    billing.reconciliation.completed
    billing.record.flagged
    churn_risk.high
    revenue_stream.created
    revenue_stream.updated
  ].freeze

  before_create :generate_signing_secret

  validates :url, presence: true,
                  format: { with: URI::DEFAULT_PARSER.make_regexp(%w[https]), message: "must be an HTTPS URL" }
  validates :event_types, presence: true
  validate  :event_types_are_supported

  scope :active,   -> { where(disabled_at: nil) }
  scope :disabled, -> { where.not(disabled_at: nil) }

  # Return endpoints subscribed to a given event type
  scope :for_event, ->(event_type) {
    active.where("event_types @> ARRAY[?]::text[]", event_type)
  }

  def disable!
    update!(disabled_at: Time.current)
  end

  def enable!
    update!(disabled_at: nil)
  end

  def rotate_secret!
    update!(signing_secret: generate_secret_value)
  end

  # HMAC-SHA256 signature for a given payload (used by DeliveryJob)
  def sign(payload)
    OpenSSL::HMAC.hexdigest("SHA256", signing_secret, payload)
  end

  private

  def generate_signing_secret
    self.signing_secret = generate_secret_value
  end

  def generate_secret_value
    "whsec_#{SecureRandom.hex(32)}"
  end

  def event_types_are_supported
    unsupported = Array(event_types) - SUPPORTED_EVENTS
    errors.add(:event_types, "contains unsupported types: #{unsupported.join(', ')}") if unsupported.any?
  end
end
