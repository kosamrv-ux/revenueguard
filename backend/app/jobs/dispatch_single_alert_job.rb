# frozen_string_literal: true

# Dispatches a single Alert record to its configured channel (email, Slack, PagerDuty).
# Called by AlertDispatchJob for each channel that needs to be notified.
class DispatchSingleAlertJob < ApplicationJob
  queue_as :alert_dispatch
  sidekiq_options retry: Alert::MAX_RETRIES

  def perform(alert_id)
    alert = Alert.includes(:organization, :anomaly_detection).find(alert_id)
    return if alert.status == "resolved"

    dispatcher = channel_dispatcher(alert)
    dispatcher.deliver!(alert)
    alert.dispatch!

    Rails.logger.info("[DispatchSingleAlertJob] Alert #{alert.id} dispatched via #{alert.channel}")
  rescue StandardError => e
    Rails.logger.error("[DispatchSingleAlertJob] Alert #{alert.id} failed: #{e.message}")
    alert&.fail!(e.message)
    raise if alert&.retryable?  # Re-raise to let Sidekiq retry
  end

  private

  def channel_dispatcher(alert)
    case alert.channel
    when "email"     then EmailAlertDispatcher
    when "slack"     then SlackAlertDispatcher
    when "pagerduty" then PagerDutyAlertDispatcher
    else raise ArgumentError, "Unknown channel: #{alert.channel}"
    end
  end

  # ---------------------------------------------------------------
  # Dispatcher implementations
  # ---------------------------------------------------------------

  module EmailAlertDispatcher
    def self.deliver!(alert)
      # In production: uses ActionMailer + SES
      # AnomalyAlertMailer.with(alert: alert).anomaly_notification.deliver_now
      Rails.logger.info("[Email] Would send to #{alert.recipient}: #{alert.subject}")
    end
  end

  module SlackAlertDispatcher
    def self.deliver!(alert)
      anomaly = alert.anomaly_detection
      return unless anomaly

      payload = {
        text: alert.subject,
        blocks: [
          {
            type: "section",
            text: {
              type: "mrkdwn",
              text: "*#{alert.subject}*\n\n" \
                    "Severity: *#{anomaly.severity.upcase}*\n" \
                    "Deviation: #{anomaly.deviation_description}\n" \
                    "Z-Score: #{anomaly.z_score&.round(2)}"
            }
          }
        ]
      }

      response = HTTParty.post(
        alert.recipient,
        body: payload.to_json,
        headers: { "Content-Type" => "application/json" },
        timeout: 10
      )

      raise "Slack returned #{response.code}: #{response.body}" unless response.success?
    end
  end

  module PagerDutyAlertDispatcher
    PAGERDUTY_API_URL = "https://events.pagerduty.com/v2/enqueue"

    def self.deliver!(alert)
      anomaly = alert.anomaly_detection
      return unless anomaly

      payload = {
        routing_key: alert.recipient,
        event_action: "trigger",
        dedup_key: "revenueguard-#{anomaly.id}",
        payload: {
          summary: alert.subject,
          severity: map_severity(anomaly.severity),
          source: "RevenueGuard",
          custom_details: {
            anomaly_type: anomaly.anomaly_type,
            z_score: anomaly.z_score,
            deviation_pct: anomaly.deviation_pct,
            organization_id: alert.organization_id
          }
        }
      }

      response = HTTParty.post(
        PAGERDUTY_API_URL,
        body: payload.to_json,
        headers: { "Content-Type" => "application/json" },
        timeout: 10
      )

      raise "PagerDuty returned #{response.code}: #{response.body}" unless response.code.in?([200, 202])
    end

    def self.map_severity(severity)
      { "critical" => "critical", "high" => "error", "medium" => "warning", "low" => "info" }.fetch(severity, "warning")
    end
  end
end
