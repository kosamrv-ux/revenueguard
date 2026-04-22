# frozen_string_literal: true

require "ruby-saml"

module Sso
  # SamlAuthenticator — handles SAML 2.0 SSO for enterprise organizations.
  #
  # Flow:
  #   1. SP-initiated: caller asks for an AuthnRequest URL → redirect user.
  #   2. IdP posts the SAMLResponse back to /auth/saml/callback.
  #   3. SamlAuthenticator#process_response validates the assertion and
  #      returns (or provisions) the local User record.
  #
  # Supports Okta and Google Workspace as primary IdP targets; any
  # SAML 2.0-compliant provider with metadata URL works.
  class SamlAuthenticator
    class AuthenticationError < StandardError; end
    class ConfigurationError  < StandardError; end

    attr_reader :organization

    def initialize(organization)
      @organization = organization
      raise ConfigurationError, "SAML not configured for this organization" unless saml_config_present?
    end

    # Returns the redirect URL the user should be sent to at the IdP
    def auth_request_url
      settings = build_settings
      request  = OneLogin::RubySaml::Authrequest.new
      request.create(settings)
    end

    # Validates the SAMLResponse and returns a User (JIT-provisioned if new)
    # @param saml_response [String] base64-encoded XML from IdP POST
    # @return [User]
    # @raise [AuthenticationError] on validation failure
    def process_response(saml_response)
      settings = build_settings
      response = OneLogin::RubySaml::Response.new(saml_response, settings:)

      unless response.is_valid?
        raise AuthenticationError, "Invalid SAML response: #{response.errors.join(', ')}"
      end

      email      = response.attributes["email"] || response.nameid
      first_name = response.attributes["firstName"] || response.attributes["first_name"]
      last_name  = response.attributes["lastName"]  || response.attributes["last_name"]

      provision_user(email:, first_name:, last_name:)
    end

    private

    def saml_config_present?
      org_saml_config[:idp_metadata_url].present? ||
        org_saml_config[:idp_sso_target_url].present?
    end

    def org_saml_config
      @org_saml_config ||= (organization.sso_config || {}).with_indifferent_access
    end

    def build_settings
      settings = OneLogin::RubySaml::Settings.new

      if org_saml_config[:idp_metadata_url].present?
        idp_metadata_parser = OneLogin::RubySaml::IdpMetadataParser.new
        settings = idp_metadata_parser.parse_remote(org_saml_config[:idp_metadata_url])
      else
        settings.idp_sso_target_url    = org_saml_config[:idp_sso_target_url]
        settings.idp_cert               = org_saml_config[:idp_cert]
      end

      settings.sp_entity_id           = "#{Rails.application.config.app_host}/auth/saml/metadata"
      settings.assertion_consumer_service_url = "#{Rails.application.config.app_host}/auth/saml/callback"
      settings.name_identifier_format = "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"
      settings.security[:authn_requests_signed]   = false
      settings.security[:want_assertions_signed]  = true
      settings
    end

    def provision_user(email:, first_name:, last_name:)
      User.transaction do
        user = User.find_or_initialize_by(email: email.downcase)

        if user.new_record?
          user.first_name = first_name
          user.last_name  = last_name
          user.password   = SecureRandom.hex(24)
          user.sso_only   = true
          user.save!

          Membership.find_or_create_by!(user:, organization:) do |m|
            m.role = "member"
          end
        end

        user
      end
    end
  end
end
