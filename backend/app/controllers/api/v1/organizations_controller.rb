# frozen_string_literal: true

module Api
  module V1
    class OrganizationsController < ApplicationController
      before_action :authorize_organization!

      def show
        render json: { data: serialize_organization(Current.organization) }
      end

      def update
        unless Current.organization.owner?(current_user)
          render json: {
            error: { code: "FORBIDDEN", message: "Only owners can update organization settings" }
          }, status: :forbidden
          return
        end

        if Current.organization.update(organization_params)
          render json: { data: serialize_organization(Current.organization) }
        else
          render json: {
            error: {
              code: "VALIDATION_ERROR",
              message: Current.organization.errors.full_messages.first,
              details: Current.organization.errors.map { |e| { field: e.attribute, message: e.message } }
            }
          }, status: :unprocessable_entity
        end
      end

      private

      def organization_params
        params.require(:organization).permit(
          :name, :billing_email, :timezone, :anomaly_threshold,
          settings: {}
        )
      end

      def serialize_organization(org)
        {
          id: org.id,
          type: "organization",
          attributes: {
            name: org.name,
            slug: org.slug,
            plan: org.plan,
            billing_email: org.billing_email,
            stripe_customer_id: org.stripe_customer_id,
            chargebee_customer_id: org.chargebee_customer_id,
            anomaly_threshold: org.anomaly_threshold,
            timezone: org.timezone,
            settings: org.settings,
            status: org.status,
            trial_ends_at: org.trial_ends_at&.iso8601,
            trial_active: org.trial_active?,
            days_remaining_in_trial: org.days_remaining_in_trial,
            stripe_configured: org.stripe_configured?,
            chargebee_configured: org.chargebee_configured?,
            created_at: org.created_at.iso8601
          }
        }
      end
    end
  end
end
