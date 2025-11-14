# frozen_string_literal: true

class ApplicationConsumer < Karafka::BaseConsumer
  # Common consumer behavior — error handling, metrics, logging

  def on_before_consume
    Rails.logger.tagged("karafka", self.class.name, topic.name) do
      Rails.logger.debug("Starting batch of #{messages.count} messages")
    end
  end

  def on_after_consume
    Rails.logger.debug("[#{self.class.name}] Batch complete")
  end
end
