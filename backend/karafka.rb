# frozen_string_literal: true

# Karafka configuration and consumer registration.
# Run with: bundle exec karafka server

require_relative "config/environment"

class KarafkaApp < Karafka::App
  setup do |config|
    config.kafka = {
      "bootstrap.servers": ENV.fetch("KAFKA_BROKERS", "localhost:9092"),
      "security.protocol": ENV.fetch("KAFKA_SECURITY_PROTOCOL", "PLAINTEXT"),
      "sasl.mechanisms": ENV.fetch("KAFKA_SASL_MECHANISMS", nil),
      "sasl.username": ENV.fetch("KAFKA_SASL_USERNAME", nil),
      "sasl.password": ENV.fetch("KAFKA_SASL_PASSWORD", nil)
    }.compact

    config.client_id = "revenueguard-#{Rails.env}"
    config.logger = Rails.logger
    config.concurrency = ENV.fetch("KARAFKA_CONCURRENCY", 5).to_i

    # Pause on errors for exponential backoff before retry
    config.pause_timeout          = 1_000   # ms
    config.pause_max_timeout      = 30_000  # ms
    config.pause_with_exponential_backoff = true

    # Max wait time for polling
    config.max_wait_time = 500  # ms

    # Shutdown gracefully
    config.shutdown_timeout = 60_000  # ms
  end

  consumer_groups.draw do
    # ------------------------------------------------------------------
    # billing-persistence: writes billing events to PostgreSQL + ClickHouse
    # ------------------------------------------------------------------
    consumer_group :billing_persistence do
      topic ENV.fetch("KAFKA_TOPIC_BILLING_EVENTS", "billing.events.v1") do
        consumer Consumers::BillingEventConsumer
        deserializer Deserializers::JsonDeserializer.new
        # Process messages in batches for ClickHouse bulk insert efficiency
        manual_offset_management false
      end
    end

    # ------------------------------------------------------------------
    # alert-consumer: processes anomaly alerts produced by ML service
    # ------------------------------------------------------------------
    consumer_group :alert_consumer do
      topic ENV.fetch("KAFKA_TOPIC_ANOMALY_ALERTS", "anomaly.alerts.v1") do
        consumer Consumers::AnomalyAlertConsumer
        deserializer Deserializers::JsonDeserializer.new
      end
    end

    # ------------------------------------------------------------------
    # audit-consumer: processes async audit report requests
    # ------------------------------------------------------------------
    consumer_group :audit_consumer do
      topic ENV.fetch("KAFKA_TOPIC_AUDIT_REQUESTS", "audit.requests.v1") do
        consumer Consumers::AuditRequestConsumer
        deserializer Deserializers::JsonDeserializer.new
      end
    end
  end
end

# Load consumer classes
Dir[Rails.root.join("app/consumers/**/*.rb")].each { |f| require f }
Dir[Rails.root.join("app/deserializers/**/*.rb")].each { |f| require f }
