# frozen_string_literal: true

module Auth
  # Handles JWT token refresh.  The client sends a valid (but potentially
  # soon-to-expire) token and receives a new one with a fresh expiry.
  # This avoids forcing the user to re-authenticate mid-session.
  class TokensController < ApplicationController
    # POST /auth/refresh
    # The authenticate_user! before_action validates the incoming token.
    def refresh
      new_token = Warden::JWTAuth::UserEncoder.new.call(
        current_user,
        :user,
        nil
      ).first

      response.set_header("Authorization", "Bearer #{new_token}")

      render json: {
        data: {
          user: {
            id: current_user.id,
            email: current_user.email,
            full_name: current_user.full_name
          }
        },
        meta: {
          token_type: "Bearer",
          message: "Token refreshed successfully"
        }
      }, status: :ok
    end
  end
end
