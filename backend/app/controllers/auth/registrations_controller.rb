# frozen_string_literal: true

module Auth
  # Handles user registration.  After sign-up the user receives a JWT in the
  # Authorization header and a confirmation email is dispatched via Devise.
  class RegistrationsController < Devise::RegistrationsController
    respond_to :json

    # POST /auth/register
    def create
      build_resource(sign_up_params)
      resource.save
      yield resource if block_given?

      if resource.persisted?
        if resource.active_for_authentication?
          sign_up(resource_name, resource)
          respond_with(resource, location: after_sign_up_path_for(resource))
        else
          expire_data_after_sign_in!
          respond_with(resource, location: after_inactive_sign_up_path_for(resource))
        end
      else
        clean_up_passwords resource
        set_minimum_password_length
        respond_with resource
      end
    end

    private

    def sign_up_params
      params.require(:user).permit(
        :email,
        :password,
        :password_confirmation,
        :first_name,
        :last_name
      )
    end

    def respond_with(resource, _opts = {})
      if resource.persisted?
        render json: {
          data: {
            user: {
              id: resource.id,
              email: resource.email,
              first_name: resource.first_name,
              last_name: resource.last_name,
              full_name: resource.full_name,
              confirmed: resource.confirmed?
            }
          },
          meta: {
            token_type: "Bearer",
            message: "Account created. Please check your email to confirm your address."
          }
        }, status: :created
      else
        render json: {
          error: {
            code: "REGISTRATION_FAILED",
            message: "Could not create account",
            details: resource.errors.map { |e| { field: e.attribute, message: e.message } }
          }
        }, status: :unprocessable_entity
      end
    end
  end
end
