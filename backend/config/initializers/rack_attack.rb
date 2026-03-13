# frozen_string_literal: true

# Rate limiting configuration using rack-attack.
# Redis is used as the cache store for distributed rate limit tracking across ECS tasks.
#
# Throttle hierarchy (applied in order; most specific wins):
#   1. Blocklist:         Explicitly blocked IPs — 403 immediately
#   2. Safelist:          Health check probes — bypass all throttles
#   3. Auth endpoints:    10 req/min/IP (sign-in), 30/min (token refresh), 5/5min (reset)
#   4. Webhook endpoints: 1,000 req/min/IP (Stripe/Chargebee burst)
#   5. Bulk import:       20 req/min/user (CPU-intensive CSV imports)
#   6. Dashboard:         60 req/min/user (expensive ClickHouse queries)
#   7. API per-user:      300 req/min/user (standard API operations)
#   8. API per-IP:        120 req/min/IP  (unauthenticated fallback)

Rack::Attack.cache.store = ActiveSupport::Cache::RedisCacheStore.new(
  url:             ENV.fetch("REDIS_URL", "redis://localhost:6379/1"),
  connect_timeout: 1,
  read_timeout:    0.5,
  write_timeout:   0.5
)

# -----------------------------------------------
# Blocklist: explicitly blocked IPs
# -----------------------------------------------

blocklist_ips = ENV.fetch("BLOCKED_IPS", "").split(",").map(&:strip).reject(&:empty?)
unless blocklist_ips.empty?
  Rack::Attack.blocklist("blocked_ips") do |req|
    blocklist_ips.include?(req.ip)
  end
end

# -----------------------------------------------
# Safelist: health checks
# -----------------------------------------------

Rack::Attack.safelist("allow_health_check") do |req|
  req.path == "/health" || req.path == "/health/ready"
end

# -----------------------------------------------
# Throttle: authentication endpoints
# -----------------------------------------------

Rack::Attack.throttle("auth/sign_in/ip", limit: 10, period: 60) do |req|
  req.ip if req.path == "/auth/sign_in" && req.post?
end

Rack::Attack.throttle("auth/token_refresh/ip", limit: 30, period: 60) do |req|
  req.ip if req.path == "/auth/token" && req.post?
end

Rack::Attack.throttle("auth/password_reset/ip", limit: 5, period: 300) do |req|
  req.ip if req.path == "/auth/password" && req.post?
end

# -----------------------------------------------
# Throttle: webhook endpoints
# -----------------------------------------------

Rack::Attack.throttle("webhooks/ip", limit: 1000, period: 60) do |req|
  req.ip if req.path.start_with?("/webhooks/")
end

# -----------------------------------------------
# Throttle: bulk import (CPU-intensive)
# -----------------------------------------------

Rack::Attack.throttle("api/bulk_import/user", limit: 20, period: 60) do |req|
  if req.path.include?("/revenue_streams/import") && req.post?
    user_id_from_token(req)
  end
end

# -----------------------------------------------
# Throttle: dashboard endpoints
# -----------------------------------------------

Rack::Attack.throttle("api/dashboards/user", limit: 60, period: 60) do |req|
  user_id_from_token(req) if req.path.include?("/dashboards/")
end

# -----------------------------------------------
# Throttle: general API — per user
# -----------------------------------------------

Rack::Attack.throttle("api/user", limit: 300, period: 60) do |req|
  user_id_from_token(req) if req.path.start_with?("/api/")
end

# -----------------------------------------------
# Throttle: general API — per IP (unauthenticated fallback)
# -----------------------------------------------

Rack::Attack.throttle("api/ip", limit: 120, period: 60) do |req|
  req.ip if req.path.start_with?("/api/") && user_id_from_token(req).nil?
end

# -----------------------------------------------
# Response for throttled requests
# -----------------------------------------------

Rack::Attack.throttled_responder = lambda do |req|
  match_data = req.env["rack.attack.match_data"]
  now        = match_data[:epoch_time]
  period     = match_data[:period]
  reset_at   = now + (period - now % period)

  headers = {
    "Content-Type"          => "application/json",
    "X-RateLimit-Limit"     => match_data[:limit].to_s,
    "X-RateLimit-Remaining" => "0",
    "X-RateLimit-Reset"     => reset_at.to_s,
    "Retry-After"           => (period - now % period).to_s
  }

  body = JSON.generate(
    error: {
      code:        "RATE_LIMITED",
      message:     "Too many requests. Please retry after the Retry-After period.",
      retry_after: (period - now % period)
    }
  )

  Rails.logger.warn(
    event:      "rate_limit_exceeded",
    throttle:   req.env["rack.attack.matched"],
    ip:         req.ip,
    path:       req.path,
    user_agent: req.user_agent
  )

  [429, headers, [body]]
end

# -----------------------------------------------
# Response for blocklisted IPs (403)
# -----------------------------------------------

Rack::Attack.blocklisted_responder = lambda do |req|
  Rails.logger.warn(event: "ip_blocklisted", ip: req.ip, path: req.path)
  [403, { "Content-Type" => "application/json" },
   [JSON.generate(error: { code: "FORBIDDEN", message: "Access denied." })]]
end

# -----------------------------------------------
# Helpers
# -----------------------------------------------

def user_id_from_token(req)
  auth_header = req.get_header("HTTP_AUTHORIZATION").to_s
  token = auth_header.delete_prefix("Bearer ").strip
  return nil if token.empty?

  payload = JWT.decode(token, ENV.fetch("JWT_SECRET"), true, algorithms: ["HS256"]).first
  "user:#{payload['sub']}"
rescue JWT::DecodeError
  nil
end
