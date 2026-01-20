# frozen_string_literal: true

# Helpers for authenticating test requests with a JWT token.
# Include in request specs with: include AuthHelpers
module AuthHelpers
  # Returns request headers with a valid JWT for the given user.
  def auth_headers_for(user)
    # Generate a token directly without going through the sign-in endpoint
    token = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first
    { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json" }
  end

  # Shorthand: create a user, org, membership, and return headers + context.
  def authenticated_context(role: "owner")
    org  = create(:organization)
    user = create(:user)
    create(:membership, user: user, organization: org, role: role, accepted_at: Time.current)
    headers = auth_headers_for(user)
    { user: user, organization: org, headers: headers }
  end
end

RSpec.configure do |config|
  config.include AuthHelpers, type: :request
end
