# frozen_string_literal: true

module Auth
  # Handles user sign-in and sign-out via Devise + JWT.
  # On successful sign-in the JWT is injected into the Authorization header
  # by devise-jwt; this controller enriches the JSON body with user profile
  # and organization membership data so the frontend can bootstrap its store.
  class SessionsController < Devise::SessionsController
    respond_to :json

    # POST /auth/sign_in
    def create
      self.resource = warden.authenticate!(auth_options)
      sign_in(resource_name, resource)
      yield resource if block_given?
      respond_with resource
    end

    # DELETE /auth/sign_out
    def destroy
      super
    end

    private

    def respond_with(resource, _opts = {})
      if resource.persisted?
        render json: {
          data: {
            user: user_payload(resource),
            organizations: organization_payload(resource)
          },
          meta: {
            token_type: "Bearer",
            message: "Signed in successfully"
          }
        }, status: :ok
      else
        render json: {
          error: {
            code: "INVALID_CREDENTIALS",
            message: "Email or password is incorrect"
          }
        }, status: :unauthorized
      end
    end

    def respond_to_on_destroy
      render json: { meta: { message: "Signed out successfully" } }, status: :ok
    end

    def user_payload(user)
      {
        id: user.id,
        email: user.email,
        first_name: user.first_name,
        last_name: user.last_name,
        full_name: user.full_name,
        confirmed: user.confirmed?,
        created_at: user.created_at
      }
    end

    def organization_payload(user)
      user.memberships.includes(:organization).map do |m|
        {
          organization_id: m.organization_id,
          organization_name: m.organization.name,
          role: m.role,
          accepted: m.accepted?
        }
      end
    end
  end
end
