# frozen_string_literal: true

# RequestTracing propagates a unique request ID through the entire request
# lifecycle so that all log lines for a given HTTP request share the same
# correlation ID.  The ID is:
#   1. Taken from the X-Request-Id header if provided by an upstream proxy (ALB)
#   2. Generated as a UUID if not present
#
# The ID is exposed in the X-Request-Id response header so clients can
# include it in support tickets for log correlation.
module RequestTracing
  extend ActiveSupport::Concern

  included do
    before_action :set_request_id
    after_action  :append_request_id_header
  end

  private

  def set_request_id
    request_id = request.headers["X-Request-Id"].presence || SecureRandom.uuid
    # Sanitize: only allow valid UUID format to prevent header injection
    request_id = SecureRandom.uuid unless request_id.match?(/\A[\w\-]{8,64}\z/)

    Current.request_id = request_id
    Rails.logger.tagged(request_id) {} # Initialize tag for this request
  end

  def append_request_id_header
    response.set_header("X-Request-Id", Current.request_id.to_s)
  end
end
