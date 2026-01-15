# frozen_string_literal: true

class AnomalyDetectionSerializer
  include JSONAPI::Serializer

  set_type :anomaly_detection

  attributes :anomaly_type,
             :severity,
             :score,
             :deviation_factor,
             :detected_at,
             :acknowledged_at,
             :is_false_positive,
             :metadata

  belongs_to :revenue_stream
  belongs_to :billing_record

  attribute :status do |obj|
    if obj.is_false_positive
      "false_positive"
    elsif obj.acknowledged_at.present?
      "acknowledged"
    else
      "open"
    end
  end

  attribute :revenue_stream_name do |obj|
    obj.revenue_stream&.name
  end

  attribute :billing_amount do |obj|
    obj.billing_record&.amount
  end

  attribute :billing_currency do |obj|
    obj.billing_record&.currency
  end
end
