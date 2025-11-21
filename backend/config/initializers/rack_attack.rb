# frozen_string_literal: true

# Rate limiting configuration using rack-attack.
# Redis is used as the cache store for distributed rate limit tracking across ECS tasks.

Rack::Attack.cache.store = ActiveSupport::Cache::RedisCacheStore.new(
  url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1")
)

# -----------------------------------------------
# Throttle: authentication endpoints
# -----------------------------------------------

# Limit sign-in attempts by IP to prevent brute-force attacks
Rack::Attack.throttle("sign_in/ip", limit: 10, period: 60) do |req|
  req.ip if req.path == "/auth/sign_in" && req.post?
end

# Limit password reset requests by IP
Rack::Attack.throttle("password_reset/ip", limit: 5, period: 300) do |req|
  req.ip if req.path == "/auth/password" && req.post?
end

# -----------------------------------------------
# Throttle: webhook endpoints
# -----------------------------------------------

# Stripe and Chargebee can send high volumes of events — generous limit
Rack::Attack.throttle("webhooks/ip", limit: 1000, period: 60) do |req|
  req.ip if req.path.start_with?("/webhooks/")
end

# -----------------------------------------------
# Throttle: API endpoints
# -----------------------------------------------

# Per-user throttle on API endpoints
Rack::Attack.throttle("api/user", limit: 300, period: 60) do |req|
  if req.path.start_with?("/api/")
    # Extract user ID from JWT without full validation (fast path)
    auth_header = req.get_header("HTTP_AUTHORIZATION") || ""
    token = auth_header.delete_prefix("Bearer ").strip
    begin
      payload = JWT.decode(token, ENV.fetch("JWT_SECRET"), true, algorithms: ["HS256"]).first
      "user:#{payload['sub']}"
    rescue JWT::DecodeError
      nil  # Let auth middleware handle invalid tokens
    end
  end
end

# Dashboard endpoints get a stricter throttle (queries can be expensive)
Rack::Attack.throttle("api/dashboards", limit: 60, period: 60) do |req|
  if req.path.include?("/dashboards/")
    auth_header = req.get_header("HTTP_AUTHORIZATION") || ""
    token = auth_header.delete_prefix("Bearer ").strip
    begin
      payload = JWT.decode(token, ENV.fetch("JWT_SECRET"), true, algorithms: ["HS256"]).first
      "dashboard:#{payload['sub']}"
    rescue JWT::DecodeError
      nil
    end
  end
end

# -----------------------------------------------
# Response for throttled requests
# -----------------------------------------------

Rack::Attack.throttled_responder = lambda do |req|
  match_data = req.env["rack.attack.match_data"]
  now = match_data[:epoch_time]
  period = match_data[:period]

  headers = {
    "Content-Type" => "application/json",
    "X-RateLimit-Limit" => match_data[:limit].to_s,
    "X-RateLimit-Remaining" => "0",
    "X-RateLimit-Reset" => (now + (period - now % period)).to_s,
    "Retry-After" => (period - now % period).to_s
  }

  body = JSON.generate(
    error: {
      code: "RATE_LIMITED",
      message: "Too many requests. Please retry after the Retry-After period."
    }
  )

  [429, headers, [body]]
end

# -----------------------------------------------
# Blocklist: explicitly blocked IPs (populated via admin or threat intel feed)
# -----------------------------------------------

blocklist = ENV.fetch("BLOCKED_IPS", "").split(",").map(&:strip).reject(&:blank?)
unless blocklist.empty?
  Rack::Attack.blocklist("blocked_ips") do |req|
    blocklist.include?(req.ip)
  end
end
