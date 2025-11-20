# frozen_string_literal: true
# =============================================================================
# RevenueGuard — Development Seed Data
# =============================================================================
# Creates realistic demo data for local development and demo environments.
# Run with: rails db:seed
# Idempotent: can be run multiple times without creating duplicates.
# =============================================================================

require "faker"

puts "Seeding RevenueGuard development data..."
puts "=" * 60

# -----------------------------------------------
# Organizations
# -----------------------------------------------

acme = Organization.find_or_create_by!(slug: "demo-acme") do |org|
  org.name           = "Acme SaaS Inc."
  org.billing_email  = "billing@demo-acme.io"
  org.plan           = "enterprise"
  org.status         = "active"
  org.stripe_customer_id = "cus_demo_acme_001"
  org.anomaly_threshold  = 2.5
  org.settings = {
    "alert_channels" => %w[email slack],
    "slack_webhook_url" => "https://hooks.slack.com/services/demo"
  }
end
puts "  Organization: #{acme.name}"

startup = Organization.find_or_create_by!(slug: "demo-startup") do |org|
  org.name           = "Velocity Startup"
  org.billing_email  = "ops@demo-startup.io"
  org.plan           = "growth"
  org.status         = "active"
  org.chargebee_customer_id = "cbcust_demo_startup_001"
  org.anomaly_threshold = 2.0
  org.trial_ends_at  = 10.days.from_now
end
puts "  Organization: #{startup.name}"

# -----------------------------------------------
# Users
# -----------------------------------------------

admin_user = User.find_or_create_by!(email: "admin@demo-acme.io") do |u|
  u.first_name = "Alex"
  u.last_name  = "Rivera"
  u.password   = "Password1!"
  u.password_confirmation = "Password1!"
  u.confirmed_at = Time.current
  u.jti = SecureRandom.uuid
end

analyst_user = User.find_or_create_by!(email: "analyst@demo-acme.io") do |u|
  u.first_name = "Sam"
  u.last_name  = "Chen"
  u.password   = "Password1!"
  u.password_confirmation = "Password1!"
  u.confirmed_at = Time.current
  u.jti = SecureRandom.uuid
end

viewer_user = User.find_or_create_by!(email: "viewer@demo-acme.io") do |u|
  u.first_name = "Jordan"
  u.last_name  = "Kim"
  u.password   = "Password1!"
  u.password_confirmation = "Password1!"
  u.confirmed_at = Time.current
  u.jti = SecureRandom.uuid
end

puts "  Users: #{admin_user.email}, #{analyst_user.email}, #{viewer_user.email}"

# -----------------------------------------------
# Memberships
# -----------------------------------------------

[
  [admin_user,   "owner"],
  [analyst_user, "analyst"],
  [viewer_user,  "viewer"]
].each do |user, role|
  Membership.find_or_create_by!(organization: acme, user: user) do |m|
    m.role        = role
    m.accepted_at = Time.current
  end
end

Membership.find_or_create_by!(organization: startup, user: admin_user) do |m|
  m.role        = "owner"
  m.accepted_at = Time.current
end

puts "  Memberships created"

# -----------------------------------------------
# Revenue Streams
# -----------------------------------------------

primary_stream = RevenueStream.find_or_create_by!(organization: acme, name: "US SaaS Subscriptions") do |s|
  s.provider    = "stripe"
  s.currency    = "USD"
  s.is_primary  = true
  s.status      = "active"
  s.provider_product_ids = %w[prod_growth prod_enterprise prod_starter]
  s.alert_policy = {
    "revenue_dip" => { "threshold" => 2.5, "channels" => %w[email slack] },
    "churn_spike" => { "threshold" => 2.0, "channels" => %w[email slack pagerduty] },
    "billing_failure" => { "threshold" => 1.5, "channels" => %w[pagerduty] }
  }
end

eu_stream = RevenueStream.find_or_create_by!(organization: acme, name: "EU Enterprise") do |s|
  s.provider    = "stripe"
  s.currency    = "EUR"
  s.is_primary  = false
  s.status      = "active"
  s.provider_product_ids = %w[prod_enterprise_eu]
end

chargebee_stream = RevenueStream.find_or_create_by!(organization: acme, name: "Chargebee Add-ons") do |s|
  s.provider    = "chargebee"
  s.currency    = "USD"
  s.is_primary  = false
  s.status      = "active"
end

startup_stream = RevenueStream.find_or_create_by!(organization: startup, name: "Main Subscription") do |s|
  s.provider    = "chargebee"
  s.currency    = "USD"
  s.is_primary  = true
  s.status      = "active"
end

puts "  Revenue streams: #{primary_stream.name}, #{eu_stream.name}, #{chargebee_stream.name}"

# -----------------------------------------------
# Billing Records — 90 days of historical data
# -----------------------------------------------

puts "  Generating billing records (90 days)..."

PLAN_AMOUNTS = {
  "plan_starter_monthly"    => 4900,   # $49
  "plan_growth_monthly"     => 14900,  # $149
  "plan_enterprise_monthly" => 49900   # $499
}.freeze

PLANS = PLAN_AMOUNTS.keys.freeze

def generate_subscription_id
  "sub_#{SecureRandom.alphanumeric(14)}"
end

def generate_customer_id
  "cus_#{SecureRandom.alphanumeric(14)}"
end

# Fixed set of customer/subscription IDs for realistic recurring patterns
customers = Array.new(50) { { customer_id: generate_customer_id, subscription_id: generate_subscription_id, plan: PLANS.sample } }

records_created = 0

90.downto(0).each do |days_ago|
  date = days_ago.days.ago.beginning_of_day

  # Regular subscription renewals (25-35 per day)
  renewal_count = rand(25..35)
  renewal_count.times do |i|
    customer = customers[i % customers.length]
    amount = PLAN_AMOUNTS[customer[:plan]]

    # Inject an anomaly: simulate revenue dip around day 45
    amount = (amount * 0.3).to_i if days_ago.between?(44, 46) && i < 5

    BillingRecord.find_or_create_by!(
      organization: acme,
      external_event_id: "evt_seed_renewal_#{days_ago}_#{i}",
      provider: "stripe"
    ) do |r|
      r.revenue_stream    = primary_stream
      r.event_type        = "invoice.paid"
      r.amount_cents      = amount + rand(-500..500)
      r.currency          = "USD"
      r.customer_id       = customer[:customer_id]
      r.subscription_id   = customer[:subscription_id]
      r.invoice_id        = "in_#{SecureRandom.alphanumeric(14)}"
      r.plan_id           = customer[:plan]
      r.billing_period_start = date
      r.billing_period_end   = date + 30.days
      r.event_occurred_at = date + rand(0..23).hours
      r.received_at       = r.event_occurred_at + rand(1..5).seconds
      r.processed         = true
    end
    records_created += 1
  end

  # New subscriptions (0-3 per day)
  new_count = rand(0..3)
  new_count.times do |i|
    plan = PLANS.sample
    BillingRecord.find_or_create_by!(
      organization: acme,
      external_event_id: "evt_seed_new_#{days_ago}_#{i}",
      provider: "stripe"
    ) do |r|
      r.revenue_stream    = primary_stream
      r.event_type        = "customer.subscription.created"
      r.amount_cents      = PLAN_AMOUNTS[plan]
      r.currency          = "USD"
      r.customer_id       = generate_customer_id
      r.subscription_id   = generate_subscription_id
      r.plan_id           = plan
      r.event_occurred_at = date + rand(0..23).hours
      r.received_at       = r.event_occurred_at + rand(1..5).seconds
      r.processed         = true
    end
    records_created += 1
  end

  # Churns (0-2 per day)
  churn_count = rand(0..2)
  # Churn spike: simulate around day 60
  churn_count = rand(5..8) if days_ago.between?(59, 61)

  churn_count.times do |i|
    customer = customers[rand(customers.length)]
    BillingRecord.find_or_create_by!(
      organization: acme,
      external_event_id: "evt_seed_churn_#{days_ago}_#{i}",
      provider: "stripe"
    ) do |r|
      r.revenue_stream    = primary_stream
      r.event_type        = "customer.subscription.deleted"
      r.amount_cents      = 0
      r.currency          = "USD"
      r.customer_id       = customer[:customer_id]
      r.subscription_id   = customer[:subscription_id]
      r.event_occurred_at = date + rand(0..23).hours
      r.received_at       = r.event_occurred_at + rand(1..5).seconds
      r.processed         = true
    end
    records_created += 1
  end

  # Occasional payment failures
  if rand < 0.15  # 15% of days have at least one failure
    BillingRecord.find_or_create_by!(
      organization: acme,
      external_event_id: "evt_seed_fail_#{days_ago}",
      provider: "stripe"
    ) do |r|
      r.revenue_stream    = primary_stream
      r.event_type        = "invoice.payment_failed"
      r.amount_cents      = 0
      r.currency          = "USD"
      r.customer_id       = customers.sample[:customer_id]
      r.event_occurred_at = date + 14.hours
      r.received_at       = r.event_occurred_at + 2.seconds
      r.processed         = true
    end
    records_created += 1
  end
end

puts "  Created #{records_created} billing records"

# -----------------------------------------------
# Anomaly Detections
# -----------------------------------------------

puts "  Creating anomaly detections..."

# Revenue dip anomaly (around 45 days ago)
revenue_dip = AnomalyDetection.find_or_create_by!(
  organization: acme,
  detected_at: 45.days.ago.noon
) do |a|
  a.revenue_stream  = primary_stream
  a.anomaly_type    = "revenue_dip"
  a.severity        = "high"
  a.z_score         = -3.2
  a.expected_value  = 85_000.00
  a.observed_value  = 52_000.00
  a.deviation_pct   = -38.8
  a.detection_window = "1d"
  a.detector_version = "zscore-v1"
  a.related_record_ids = []
  a.acknowledged    = true
  a.acknowledged_by = admin_user
  a.acknowledged_at = 44.days.ago.noon
  a.notes = "Identified as partial Stripe outage on 2025-09-30. Resolved next day."
end

# Churn spike (around 60 days ago)
churn_spike = AnomalyDetection.find_or_create_by!(
  organization: acme,
  detected_at: 60.days.ago.noon
) do |a|
  a.revenue_stream  = primary_stream
  a.anomaly_type    = "churn_spike"
  a.severity        = "critical"
  a.z_score         = 4.7
  a.expected_value  = 1.8
  a.observed_value  = 7.5
  a.deviation_pct   = 316.7
  a.detection_window = "1d"
  a.detector_version = "zscore-v1"
  a.acknowledged    = true
  a.acknowledged_by = admin_user
  a.acknowledged_at = 59.days.ago.noon
  a.notes = "Pricing change announcement caused temporary churn spike. Stabilized within 3 days."
end

# Recent unacknowledged anomaly
recent_anomaly = AnomalyDetection.find_or_create_by!(
  organization: acme,
  detected_at: 2.hours.ago
) do |a|
  a.revenue_stream  = primary_stream
  a.anomaly_type    = "unexpected_surge"
  a.severity        = "medium"
  a.z_score         = 2.8
  a.expected_value  = 92_000.00
  a.observed_value  = 134_000.00
  a.deviation_pct   = 45.7
  a.detection_window = "1h"
  a.detector_version = "zscore-v1"
  a.acknowledged    = false
end

puts "  Created #{AnomalyDetection.count} anomaly detections"

# -----------------------------------------------
# Alerts
# -----------------------------------------------

[
  { anomaly: churn_spike, channel: "email", recipient: "admin@demo-acme.io",
    subject: "[CRITICAL] Churn spike detected — 7.5% in last 24h", status: "resolved" },
  { anomaly: churn_spike, channel: "slack", recipient: "#revenue-alerts",
    subject: nil, status: "resolved" },
  { anomaly: churn_spike, channel: "pagerduty", recipient: "revenue-oncall",
    subject: nil, status: "resolved" },
  { anomaly: recent_anomaly, channel: "email", recipient: "admin@demo-acme.io",
    subject: "[MEDIUM] Unexpected revenue surge — 45.7% above baseline", status: "dispatched" }
].each_with_index do |alert_attrs, idx|
  Alert.find_or_create_by!(
    organization: acme,
    anomaly_detection: alert_attrs[:anomaly],
    channel: alert_attrs[:channel]
  ) do |a|
    a.recipient      = alert_attrs[:recipient]
    a.subject        = alert_attrs[:subject]
    a.status         = alert_attrs[:status]
    a.dispatched_at  = alert_attrs[:anomaly].detected_at + 30.seconds
    a.resolved_at    = alert_attrs[:status] == "resolved" ? alert_attrs[:anomaly].acknowledged_at : nil
    a.resolved_by    = alert_attrs[:status] == "resolved" ? admin_user : nil
    a.correlation_id = SecureRandom.uuid
    a.retry_count    = 0
  end
end

puts "  Created #{Alert.count} alerts"

# -----------------------------------------------
# Audit Reports
# -----------------------------------------------

completed_report = AuditReport.find_or_create_by!(
  organization: acme,
  report_type: "billing_accuracy",
  period_start: 90.days.ago.to_date,
  period_end: 60.days.ago.to_date
) do |r|
  r.revenue_stream        = primary_stream
  r.requested_by          = admin_user
  r.status                = "completed"
  r.total_billed_cents    = 7_234_500
  r.total_expected_cents  = 7_250_000
  r.discrepancy_cents     = -15_500
  r.discrepancy_pct       = -0.21
  r.findings_count        = 2
  r.findings = [
    {
      "type" => "small_discrepancy",
      "customer_id" => "cus_demo_001",
      "billed_cents" => 14_900,
      "expected_cents" => 14_900,
      "note" => "Within tolerance"
    },
    {
      "type" => "credit_applied",
      "customer_id" => "cus_demo_042",
      "billed_cents" => 0,
      "expected_cents" => 14_900,
      "note" => "Annual credit applied — approved by sales"
    }
  ]
  r.completed_at = 85.days.ago
end

puts "  Created #{AuditReport.count} audit reports"

puts ""
puts "=" * 60
puts "Seed complete!"
puts ""
puts "Login credentials:"
puts "  Owner:    admin@demo-acme.io / Password1!"
puts "  Analyst:  analyst@demo-acme.io / Password1!"
puts "  Viewer:   viewer@demo-acme.io / Password1!"
puts ""
puts "Organizations:"
puts "  #{acme.name} (#{acme.slug})"
puts "  #{startup.name} (#{startup.slug})"
puts ""
puts "Billing records: #{BillingRecord.count}"
puts "Anomaly detections: #{AnomalyDetection.count}"
puts "Alerts: #{Alert.count}"
