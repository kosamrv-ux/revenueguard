# frozen_string_literal: true

# Exposes Prometheus-compatible metrics at GET /metrics.
# This endpoint is NOT authenticated — it should be restricted to internal
# network access via security group rules (not exposed on the public ALB).
#
# In production, a Prometheus sidecar or ECS service discovery scrapes this
# endpoint and forwards to Grafana Cloud.
class MetricsController < ActionController::API
  # Prometheus text format content type
  PROMETHEUS_CONTENT_TYPE = "text/plain; version=0.0.4; charset=utf-8"

  # Safeguard: only allow from internal CIDR ranges
  before_action :verify_internal_request

  def show
    render plain: MetricsCollector.to_prometheus_text,
           content_type: PROMETHEUS_CONTENT_TYPE
  end

  private

  def verify_internal_request
    allowed_cidrs = ENV.fetch("METRICS_ALLOWED_CIDRS", "127.0.0.1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16")
    allowed_ranges = allowed_cidrs.split(",").map(&:strip)

    unless request_ip_allowed?(allowed_ranges)
      render json: { error: { code: "FORBIDDEN", message: "Metrics endpoint is internal only" } },
             status: :forbidden
    end
  end

  def request_ip_allowed?(allowed_cidrs)
    client_ip = request.remote_ip
    allowed_cidrs.any? do |cidr|
      if cidr.include?("/")
        ip_in_cidr?(client_ip, cidr)
      else
        client_ip == cidr
      end
    end
  end

  def ip_in_cidr?(ip, cidr)
    require "ipaddr"
    IPAddr.new(cidr).include?(IPAddr.new(ip))
  rescue IPAddr::InvalidAddressError
    false
  end
end
