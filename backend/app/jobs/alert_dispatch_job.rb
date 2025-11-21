# frozen_string_literal: true

# Dispatches alerts for an AnomalyDetection to all configured channels
# based on the organization's alert policy and revenue stream settings.
class AlertDispatchJob < ApplicationJob
  queue_as :alert_dispatch
  sidekiq_options retry: 3

  def perform(anomaly_detection_id)
    anomaly = AnomalyDetection
      .includes(:organization, :revenue_stream)
      .find(anomaly_detection_id)

    # Don't dispatch alerts for acknowledged or false-positive anomalies
    return if anomaly.acknowledged? || anomaly.false_positive?

    org = anomaly.organization
    channels = determine_channels(org, anomaly)

    Rails.logger.info(
      "[AlertDispatchJob] Dispatching #{channels.size} alert(s) for " \
      "anomaly=#{anomaly_detection_id} severity=#{anomaly.severity}"
    )

    channels.each do |channel_config|
      Alert.create!(
        organization: org,
        anomaly_detection: anomaly,
        channel: channel_config[:channel],
        recipient: channel_config[:recipient],
        subject: build_subject(anomaly),
        status: "pending"
      ).tap { |alert| DispatchSingleAlertJob.perform_later(alert.id) }
    end
  end

  private

  def determine_channels(org, anomaly)
    stream_policy = anomaly.revenue_stream&.alert_policy_for(anomaly.anomaly_type) || {}
    org_settings  = org.settings

    channels = []

    # Email alert to billing contact
    billing_email = org.billing_email
    if alert_severity_qualifies?(:email, anomaly.severity)
      channels << { channel: "email", recipient: billing_email }
    end

    # Slack webhook from org settings or stream-level override
    slack_webhook = stream_policy["slack_webhook_url"] ||
                    org_settings["slack_webhook_url"] ||
                    ENV["SLACK_WEBHOOK_URL"]
    if slack_webhook.present? && alert_severity_qualifies?(:slack, anomaly.severity)
      channels << { channel: "slack", recipient: slack_webhook }
    end

    # PagerDuty for critical/high alerts
    pagerduty_key = ENV["PAGERDUTY_SERVICE_KEY"]
    if pagerduty_key.present? && anomaly.severity.in?(%w[critical high])
      channels << { channel: "pagerduty", recipient: pagerduty_key }
    end

    channels
  end

  def alert_severity_qualifies?(channel, severity)
    minimum_severity = case channel
    when :email      then "medium"
    when :slack      then "medium"
    when :pagerduty  then "high"
    end

    severity_rank(severity) >= severity_rank(minimum_severity)
  end

  def severity_rank(severity)
    { "low" => 0, "medium" => 1, "high" => 2, "critical" => 3 }.fetch(severity, 0)
  end

  def build_subject(anomaly)
    type_label = anomaly.anomaly_type.humanize
    "[#{anomaly.severity.upcase}] #{type_label} detected — #{anomaly.deviation_description}"
  end
end
