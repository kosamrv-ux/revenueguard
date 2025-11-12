# frozen_string_literal: true

class BillingRecord < ApplicationRecord
  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  belongs_to :organization
  belongs_to :revenue_stream, optional: true

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :external_event_id, presence: true
  validates :provider,          presence: true, inclusion: { in: %w[stripe chargebee manual] }
  validates :event_type,        presence: true
  validates :amount_cents,      presence: true, numericality: { only_integer: true }
  validates :currency,          presence: true, length: { is: 3 }
  validates :event_occurred_at, presence: true
  validates :external_event_id, uniqueness: { scope: %i[organization_id provider],
                                              message: "event already processed" }

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :for_provider,   ->(p)   { where(provider: p) }
  scope :for_event_type, ->(et)  { where(event_type: et) }
  scope :in_period,      ->(from, to) { where(event_occurred_at: from..to) }
  scope :unprocessed,    -> { where(processed: false) }
  scope :revenue_events, -> { where(event_type: %w[invoice.paid subscription.renewed charge.succeeded]) }
  scope :churn_events,   -> { where(event_type: %w[subscription.deleted subscription.cancelled customer.subscription.deleted]) }

  # ---------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------
  after_create :enqueue_anomaly_check

  # ---------------------------------------------------------------
  # Class Methods
  # ---------------------------------------------------------------

  def self.total_revenue_cents(from:, to:)
    revenue_events.in_period(from, to).sum(:amount_cents)
  end

  def self.by_event_type_breakdown(from:, to:)
    in_period(from, to)
      .group(:event_type)
      .sum(:amount_cents)
  end

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def amount_dollars
    amount_cents / 100.0
  end

  def revenue_event?
    event_type.in?(%w[invoice.paid subscription.renewed charge.succeeded])
  end

  def churn_event?
    event_type.in?(%w[subscription.deleted subscription.cancelled customer.subscription.deleted])
  end

  def failed_payment?
    event_type.in?(%w[invoice.payment_failed charge.failed])
  end

  def purge_raw_payload!
    update_column(:raw_payload, nil)
  end

  private

  def enqueue_anomaly_check
    TriggerAnomalyCheckJob.perform_later(id)
  end
end
