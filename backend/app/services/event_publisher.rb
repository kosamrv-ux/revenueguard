# frozen_string_literal: true

# EventPublisher — central bus for internal events that need to be fanned out
# to registered WebhookEndpoints.
#
# Usage:
#   EventPublisher.publish("anomaly.detected", anomaly, organization: anomaly.organization)
#
# The publisher is synchronous (finds relevant endpoints) but delegates actual
# HTTP delivery to WebhookDeliveryJob so the originating request is not blocked.
class EventPublisher
  class << self
    # @param event_type [String]  one of WebhookEndpoint::SUPPORTED_EVENTS
    # @param resource   [Object]  the AR record that triggered the event
    # @param organization [Organization]  used to scope endpoint lookup
    def publish(event_type, resource, organization:)
      endpoints = WebhookEndpoint.for_event(event_type).accessible_by_org(organization)
      return if endpoints.empty?

      payload = build_payload(event_type, resource)
      payload_json = payload.to_json

      endpoints.each do |endpoint|
        WebhookDeliveryJob.perform_later(endpoint.id, event_type, payload_json)
      end

      Rails.logger.info(
        event:        "event_published",
        event_type:,
        resource_type: resource.class.name,
        resource_id:   resource.id,
        endpoint_count: endpoints.size,
        organization_id: organization.id
      )
    end

    private

    def build_payload(event_type, resource)
      {
        id:            SecureRandom.uuid,
        event:         event_type,
        created_at:    Time.current.iso8601,
        api_version:   "2026-04-28",
        data:          serialize_resource(resource)
      }
    end

    def serialize_resource(resource)
      case resource
      when AnomalyDetection
        {
          type:           "anomaly_detection",
          id:             resource.id,
          severity:       resource.severity,
          revenue_stream_id: resource.revenue_stream_id,
          detected_at:    resource.detected_at&.iso8601,
          description:    resource.description
        }
      when Alert
        {
          type:       "alert",
          id:         resource.id,
          level:      resource.level,
          message:    resource.message,
          resolved:   resource.resolved_at.present?,
          created_at: resource.created_at.iso8601
        }
      when BillingRecord
        {
          type:              "billing_record",
          id:                resource.id,
          customer_id:       resource.customer_id,
          amount_cents:      resource.amount_cents,
          currency:          resource.currency,
          billing_period_start: resource.billing_period_start&.iso8601
        }
      else
        { type: resource.class.name.underscore, id: resource.id }
      end
    end
  end
end
