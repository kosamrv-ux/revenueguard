# frozen_string_literal: true

# Concern that adds per-user rate limit headers to API responses.
# Hard rate limiting is enforced by Rack::Attack middleware; this concern
# surfaces remaining quota information to clients.
module RateLimitable
  extend ActiveSupport::Concern

  included do
    after_action :append_rate_limit_headers
  end

  private

  def append_rate_limit_headers
    return unless current_user

    key    = "rate_limit:#{current_user.id}"
    count  = Rails.cache.read(key).to_i
    limit  = 1000
    remaining = [limit - count, 0].max

    response.set_header("X-RateLimit-Limit",     limit.to_s)
    response.set_header("X-RateLimit-Remaining", remaining.to_s)
    response.set_header("X-RateLimit-Reset",     1.hour.from_now.to_i.to_s)
  end
end
