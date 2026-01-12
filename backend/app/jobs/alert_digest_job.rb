# frozen_string_literal: true

# AlertDigestJob sends a daily email digest of unresolved anomaly alerts
# to all organization owners.  Runs at 8 AM UTC via sidekiq-scheduler.
class AlertDigestJob < ApplicationJob
  queue_as :notifications
  sidekiq_options retry: 3

  def perform(organization_id = nil)
    scope = organization_id ? Organization.where(id: organization_id) : Organization.all
    scope.find_each { |org| process_org(org) }
  end

  private

  def process_org(org)
    unresolved = Alert.where(organization: org)
                      .unresolved
                      .where("created_at >= ?", 24.hours.ago)
                      .includes(:anomaly_detection)

    return if unresolved.empty?

    critical_count = unresolved.where(severity: "critical").count
    high_count     = unresolved.where(severity: "high").count

    org.memberships.owners.includes(:user).each do |membership|
      AlertMailer.daily_digest(
        user:          membership.user,
        organization:  org,
        alert_count:   unresolved.count,
        critical_count: critical_count,
        high_count:    high_count,
        alerts:        unresolved.limit(10)
      ).deliver_later
    end

    Rails.logger.info(
      event: "alert_digest_sent",
      organization_id: org.id,
      alert_count: unresolved.count,
      critical_count: critical_count
    )
  end
end
