# frozen_string_literal: true

# RateLimiter — per-organization request rate limiting via Redis sliding window.
#
# Applied as a before_action in BaseController and V2::BaseController.
# Limits are enforced per organization (not per IP) to prevent one large
# enterprise org from being throttled by a noisy neighbour on the same IP range.
#
# Limits by plan (requests per minute):
#   starter:    60
#   growth:    300
#   enterprise: 1_000
#
# Headers returned on every response:
#   X-RateLimit-Limit:     <plan limit>
#   X-RateLimit-Remaining: <remaining in current window>
#   X-RateLimit-Reset:     <Unix epoch when window resets>
module RateLimiter
  extend ActiveSupport::Concern

  LIMITS = {
    "starter"    => 60,
    "growth"     => 300,
    "enterprise" => 1_000
  }.freeze
  WINDOW_SECONDS = 60
  DEFAULT_PLAN   = "starter"

  included do
    before_action :enforce_rate_limit
  end

  private

  def enforce_rate_limit
    return unless current_organization

    plan  = current_organization.plan&.downcase || DEFAULT_PLAN
    limit = LIMITS[plan] || LIMITS[DEFAULT_PLAN]

    window_start = (Time.current.to_i / WINDOW_SECONDS) * WINDOW_SECONDS
    reset_at     = window_start + WINDOW_SECONDS
    key          = "rg:rl:#{current_organization.id}:#{window_start}"

    redis  = Rails.cache.redis rescue Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"))
    count  = redis.incr(key)
    redis.expire(key, WINDOW_SECONDS * 2) if count == 1

    remaining = [limit - count, 0].max

    response.set_header("X-RateLimit-Limit",     limit.to_s)
    response.set_header("X-RateLimit-Remaining", remaining.to_s)
    response.set_header("X-RateLimit-Reset",     reset_at.to_s)

    return unless count > limit

    render json: {
      errors: [{
        code:   "rate_limit_exceeded",
        title:  "Rate limit exceeded",
        detail: "You have exceeded #{limit} requests per minute for the #{plan} plan. " \
                "Resets at #{Time.zone.at(reset_at).iso8601}."
      }]
    }, status: :too_many_requests
  end
end
