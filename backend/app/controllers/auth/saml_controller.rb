# frozen_string_literal: true

module Auth
  # SamlController — SP-initiated SAML 2.0 SSO endpoints.
  #
  # Routes (added to routes.rb under the `auth` namespace):
  #   GET  /auth/saml/init      → redirect to IdP
  #   POST /auth/saml/callback  → process SAMLResponse, issue JWT
  #   GET  /auth/saml/metadata  → SP metadata XML (for IdP registration)
  class SamlController < ApplicationController
    skip_before_action :authenticate_user!

    # GET /auth/saml/init?org=<slug>
    def init
      org  = Organization.find_by!(slug: params[:org])
      auth = Sso::SamlAuthenticator.new(org)
      redirect_to auth.auth_request_url, allow_other_host: true
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Organization not found" }, status: :not_found
    rescue Sso::SamlAuthenticator::ConfigurationError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    # POST /auth/saml/callback
    def callback
      org  = Organization.find_by!(slug: params[:org])
      auth = Sso::SamlAuthenticator.new(org)
      user = auth.process_response(params[:SAMLResponse])

      token = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first
      render json: {
        token:      token,
        user:       { id: user.id, email: user.email }
      }
    rescue Sso::SamlAuthenticator::AuthenticationError => e
      render json: { error: e.message }, status: :unauthorized
    end

    # GET /auth/saml/metadata
    def metadata
      org  = Organization.find_by!(slug: params[:org])
      auth = Sso::SamlAuthenticator.new(org)
      render xml: auth.sp_metadata_xml
    end
  end
end
