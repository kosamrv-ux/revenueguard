# frozen_string_literal: true

module Integrations
  # SlackNotifier — sends anomaly and alert notifications to a configured
  # Slack channel via Incoming Webhook.
  #
  # Organizations configure a Slack webhook URL and optional channel override
  # in their integration settings. Notifications are fire-and-forget (async via
  # SlackNotificationJob) so they never block the originating request.
  #
  # Message format: Block Kit with contextual color coding per severity.
  class SlackNotifier
    SEVERITY_COLORS = {
      "critical" => "#FF0000",
      "high"     => "#FF6B00",
      "medium"   => "#FFC107",
      "low"      => "#28A745"
    }.freeze

    def initialize(organization)
      @organization = organization
      @webhook_url  = organization.slack_webhook_url
    end

    def configured?
      @webhook_url.present?
    end

    # @param anomaly [AnomalyDetection]
    def notify_anomaly(anomaly)
      return unless configured?

      stream_name = anomaly.revenue_stream&.name || "Unknown stream"
      color       = SEVERITY_COLORS[anomaly.severity] || "#888888"

      payload = {
        username:    "RevenueGuard",
        icon_emoji:  ":bar_chart:",
        attachments: [
          {
            color:,
            blocks: [
              {
                type: "header",
                text: { type: "plain_text", text: "#{anomaly.severity.capitalize} Revenue Anomaly Detected" }
              },
              {
                type: "section",
                fields: [
                  { type: "mrkdwn", text: "*Stream:*\n#{stream_name}" },
                  { type: "mrkdwn", text: "*Severity:*\n#{anomaly.severity.capitalize} (#{anomaly.severity_score.round(1)})" },
                  { type: "mrkdwn", text: "*Detected at:*\n#{anomaly.detected_at&.strftime('%Y-%m-%d %H:%M UTC')}" },
                  { type: "mrkdwn", text: "*Organization:*\n#{@organization.name}" }
                ]
              },
              {
                type: "section",
                text: { type: "mrkdwn", text: "*Description:*\n#{anomaly.description}" }
              },
              {
                type: "actions",
                elements: [
                  {
                    type:  "button",
                    text:  { type: "plain_text", text: "View in RevenueGuard" },
                    url:   anomaly_url(anomaly),
                    style: "primary"
                  }
                ]
              }
            ]
          }
        ]
      }

      deliver(payload)
    end

    # @param alert [Alert]
    def notify_alert(alert)
      return unless configured?

      payload = {
        username:   "RevenueGuard",
        icon_emoji: ":warning:",
        text:       "*[#{@organization.name}] #{alert.level.upcase} Alert:* #{alert.message}",
        attachments: [
          {
            color:  alert.level == "critical" ? "#FF0000" : "#FFC107",
            footer: "RevenueGuard Alerts • #{Time.current.utc.strftime('%Y-%m-%d %H:%M UTC')}"
          }
        ]
      }

      deliver(payload)
    end

    private

    def deliver(payload)
      response = HTTParty.post(
        @webhook_url,
        headers: { "Content-Type" => "application/json" },
        body:    payload.to_json,
        timeout: 5
      )

      unless response.success?
        Rails.logger.warn(
          event:           "slack_notification_failed",
          organization_id: @organization.id,
          http_status:     response.code,
          body:            response.body&.truncate(200)
        )
      end

      response.success?
    rescue HTTParty::Error, Net::OpenTimeout, Net::ReadTimeout => e
      Rails.logger.error(
        event:           "slack_notification_error",
        organization_id: @organization.id,
        error:           e.message
      )
      false
    end

    def anomaly_url(anomaly)
      "#{Rails.application.config.app_host}/anomalies/#{anomaly.id}"
    end
  end
end
