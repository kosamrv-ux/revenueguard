# frozen_string_literal: true

# Concern mixed into ApplicationController to provide JWT-based authentication
# helpers used across all API endpoints.  Devise-jwt handles token validation;
# this concern adds convenience methods and structured error responses.
module JwtAuthenticatable
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_user!
  end

  private

  # Override Devise's default 401 response to return structured JSON.
  def authenticate_user!
    super
  rescue StandardError
    render json: {
      error: {
        code: "UNAUTHORIZED",
        message: "Authentication required. Provide a valid Bearer token."
      }
    }, status: :unauthorized
  end

  # Extract raw JWT from Authorization header for audit logging.
  def current_jwt_payload
    return @current_jwt_payload if defined?(@current_jwt_payload)

    token = request.headers["Authorization"]&.split(" ")&.last
    return @current_jwt_payload = nil unless token

    @current_jwt_payload = Warden::JWTAuth::TokenDecoder.new.call(token)
  rescue JWT::DecodeError
    @current_jwt_payload = nil
  end

  # Return the JTI claim — used for audit trail correlation.
  def current_jti
    current_jwt_payload&.fetch("jti", nil)
  end

  # Check that the token's embedded org membership covers the requested org.
  def token_covers_organization?(org_id)
    memberships = current_jwt_payload&.fetch("org_memberships", []) || []
    memberships.any? { |m| m["org_id"] == org_id }
  end
end
