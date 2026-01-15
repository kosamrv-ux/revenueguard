# frozen_string_literal: true

class AlertSerializer
  include JSONAPI::Serializer

  set_type :alert

  attributes :channel,
             :severity,
             :status,
             :sent_at,
             :resolved_at,
             :metadata

  belongs_to :anomaly_detection

  attribute :message do |obj|
    obj.metadata&.dig("message")
  end

  attribute :anomaly_type do |obj|
    obj.anomaly_detection&.anomaly_type
  end

  attribute :revenue_stream_name do |obj|
    obj.anomaly_detection&.revenue_stream&.name
  end
end
