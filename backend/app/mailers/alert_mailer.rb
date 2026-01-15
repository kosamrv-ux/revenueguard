# frozen_string_literal: true

class AlertMailer < ApplicationMailer
  # Sends a single critical anomaly alert to the organization owner.
  # Called immediately when a critical-severity anomaly is detected.
  def critical_alert(user:, organization:, anomaly:, alert:)
    @user         = user
    @organization = organization
    @anomaly      = anomaly
    @alert        = alert
    @dashboard_url = "#{ENV.fetch('APP_URL', 'https://app.revenueguard.io')}/dashboard"

    mail(
      to: user.email,
      subject: "[RevenueGuard] Critical Revenue Anomaly Detected — #{organization.name}"
    )
  end

  # Sends a daily digest of unresolved alerts.
  # Called by AlertDigestJob at 8 AM UTC.
  def daily_digest(user:, organization:, alert_count:, critical_count:, high_count:, alerts:)
    @user          = user
    @organization  = organization
    @alert_count   = alert_count
    @critical_count = critical_count
    @high_count    = high_count
    @alerts        = alerts
    @dashboard_url = "#{ENV.fetch('APP_URL', 'https://app.revenueguard.io')}/anomalies"

    mail(
      to: user.email,
      subject: "[RevenueGuard] Daily Alert Digest — #{alert_count} unresolved alert#{'s' if alert_count != 1} (#{organization.name})"
    )
  end

  # Sends billing reconciliation completion notification.
  def reconciliation_complete(user:, organization:, report:)
    @user          = user
    @organization  = organization
    @report        = report
    @summary       = report.summary || {}
    @report_url    = "#{ENV.fetch('APP_URL', 'https://app.revenueguard.io')}/audit-reports/#{report.id}"

    mail(
      to: user.email,
      subject: "[RevenueGuard] Billing Reconciliation Complete — #{@summary.fetch('discrepancy_count', 0)} discrepancies found"
    )
  end
end
