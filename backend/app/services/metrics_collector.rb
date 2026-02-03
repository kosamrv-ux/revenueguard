# frozen_string_literal: true

# MetricsCollector provides a lightweight Prometheus-compatible metrics
# instrumentation layer without requiring the prometheus-client gem.
#
# Metrics are stored in Redis and exposed via GET /metrics in Prometheus
# text exposition format.  For production, these are scraped by a sidecar
# Prometheus agent and forwarded to Grafana Cloud.
#
# Metric types implemented:
#   - Counter:   monotonically increasing count (anomalies detected, alerts sent)
#   - Gauge:     point-in-time value (active jobs, queue depth)
#   - Histogram: distribution of values (request latency, detection duration)
module MetricsCollector
  REDIS_KEY_PREFIX = "metrics:revenueguard"
  HISTOGRAM_BUCKETS = [0.01, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0, 10.0].freeze

  extend self

  # ---------------------------------------------------------------
  # Counter operations
  # ---------------------------------------------------------------

  def increment(metric, labels: {}, by: 1)
    key = counter_key(metric, labels)
    redis.incrby(key, by)
  end

  def counter_value(metric, labels: {})
    redis.get(counter_key(metric, labels)).to_i
  end

  # ---------------------------------------------------------------
  # Gauge operations
  # ---------------------------------------------------------------

  def gauge_set(metric, value, labels: {})
    redis.set(gauge_key(metric, labels), value.to_f)
  end

  def gauge_value(metric, labels: {})
    redis.get(gauge_key(metric, labels)).to_f
  end

  # ---------------------------------------------------------------
  # Histogram (simplified: bucket counters + sum/count)
  # ---------------------------------------------------------------

  def histogram_observe(metric, value, labels: {})
    base = histogram_key(metric, labels)
    redis.pipelined do |pipe|
      HISTOGRAM_BUCKETS.each do |bucket|
        pipe.incr("#{base}:le=#{bucket}") if value <= bucket
      end
      pipe.incr("#{base}:le=+Inf")
      pipe.incrbyfloat("#{base}:sum", value)
      pipe.incr("#{base}:count")
    end
  end

  # ---------------------------------------------------------------
  # Business metric shortcuts
  # ---------------------------------------------------------------

  def record_anomaly_detected(severity:, stream_type:)
    increment("anomalies_detected_total", labels: { severity: severity, stream_type: stream_type })
  end

  def record_alert_dispatched(channel:, severity:)
    increment("alerts_dispatched_total", labels: { channel: channel, severity: severity })
  end

  def record_request_duration(path:, method:, status:, duration_seconds:)
    histogram_observe("http_request_duration_seconds",
      duration_seconds,
      labels: { path: path, method: method, status: status })
  end

  def record_reconciliation_run(discrepancy_count:, duration_seconds:)
    increment("billing_reconciliations_total")
    increment("billing_discrepancies_total", by: discrepancy_count)
    histogram_observe("reconciliation_duration_seconds", duration_seconds)
  end

  # ---------------------------------------------------------------
  # Prometheus text format export
  # ---------------------------------------------------------------

  def to_prometheus_text
    lines = []

    # Export anomaly counter
    keys = redis.keys("#{REDIS_KEY_PREFIX}:counter:anomalies_detected_total*")
    keys.each do |key|
      labels = parse_labels_from_key(key)
      value  = redis.get(key).to_i
      lines << "revenueguard_anomalies_detected_total{#{format_labels(labels)}} #{value}"
    end

    # Export alert counter
    keys = redis.keys("#{REDIS_KEY_PREFIX}:counter:alerts_dispatched_total*")
    keys.each do |key|
      labels = parse_labels_from_key(key)
      value  = redis.get(key).to_i
      lines << "revenueguard_alerts_dispatched_total{#{format_labels(labels)}} #{value}"
    end

    lines.join("\n") + "\n"
  end

  private

  def redis
    @redis ||= Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1"))
  end

  def counter_key(metric, labels)
    "#{REDIS_KEY_PREFIX}:counter:#{metric}#{label_suffix(labels)}"
  end

  def gauge_key(metric, labels)
    "#{REDIS_KEY_PREFIX}:gauge:#{metric}#{label_suffix(labels)}"
  end

  def histogram_key(metric, labels)
    "#{REDIS_KEY_PREFIX}:histogram:#{metric}#{label_suffix(labels)}"
  end

  def label_suffix(labels)
    return "" if labels.empty?
    "{" + labels.map { |k, v| "#{k}=\"#{v}\"" }.join(",") + "}"
  end

  def format_labels(labels)
    labels.map { |k, v| "#{k}=\"#{v}\"" }.join(",")
  end

  def parse_labels_from_key(key)
    match = key.match(/\{(.+)\}/)
    return {} unless match

    match[1].scan(/(\w+)="([^"]*)"/).to_h
  end
end
