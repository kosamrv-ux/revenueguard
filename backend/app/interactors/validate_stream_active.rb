# frozen_string_literal: true

class ValidateStreamActive
  include Interactor

  def call
    stream = context.stream
    unless stream.is_a?(RevenueStream)
      context.fail!(message: "stream must be a RevenueStream instance")
      return
    end

    unless stream.active?
      Rails.logger.info(
        event: "anomaly_detection_skipped",
        reason: "stream_inactive",
        revenue_stream_id: stream.id
      )
      context.fail!(message: "Stream #{stream.id} is inactive — skipping detection")
    end
  end
end
