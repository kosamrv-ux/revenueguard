# frozen_string_literal: true

module Auth
  # Handles password reset flows via Devise recoverable.
  # POST /auth/password — sends reset instructions
  # PUT  /auth/password — updates password given reset token
  class PasswordsController < Devise::PasswordsController
    respond_to :json

    private

    def respond_with(resource, _opts = {})
      if resource.errors.empty?
        render json: {
          meta: { message: "Password reset instructions sent to #{resource.email}" }
        }, status: :ok
      else
        render json: {
          error: {
            code: "PASSWORD_RESET_FAILED",
            message: resource.errors.full_messages.join(", ")
          }
        }, status: :unprocessable_entity
      end
    end
  end
end
