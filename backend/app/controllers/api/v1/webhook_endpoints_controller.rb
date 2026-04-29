# frozen_string_literal: true

module Api
  module V1
    class WebhookEndpointsController < ApplicationController
      before_action :authenticate_user!
      before_action :require_org_admin!
      before_action :set_endpoint, only: %i[show update destroy disable enable test_delivery]

      # GET /api/v1/organizations/:organization_id/webhook_endpoints
      def index
        endpoints = current_organization.webhook_endpoints.order(created_at: :desc)
        render json: { data: endpoints.map { serialize(_1) } }
      end

      # POST /api/v1/organizations/:organization_id/webhook_endpoints
      def create
        endpoint = current_organization.webhook_endpoints.build(endpoint_params)
        if endpoint.save
          render json: { data: serialize(endpoint) }, status: :created
        else
          render json: { errors: endpoint.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # GET /api/v1/organizations/:organization_id/webhook_endpoints/:id
      def show
        render json: { data: serialize(@endpoint) }
      end

      # PATCH /api/v1/organizations/:organization_id/webhook_endpoints/:id
      def update
        if @endpoint.update(endpoint_params)
          render json: { data: serialize(@endpoint) }
        else
          render json: { errors: @endpoint.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/organizations/:organization_id/webhook_endpoints/:id
      def destroy
        @endpoint.destroy!
        head :no_content
      end

      # POST /api/v1/organizations/:organization_id/webhook_endpoints/:id/disable
      def disable
        @endpoint.disable!
        render json: { data: serialize(@endpoint) }
      end

      # POST /api/v1/organizations/:organization_id/webhook_endpoints/:id/enable
      def enable
        @endpoint.enable!
        render json: { data: serialize(@endpoint) }
      end

      # POST /api/v1/organizations/:organization_id/webhook_endpoints/:id/test
      # Sends a ping event to verify connectivity
      def test_delivery
        payload = { event: "ping", timestamp: Time.current.iso8601, organization_id: current_organization.id }
        WebhookDeliveryJob.perform_later(@endpoint.id, "ping", payload.to_json)
        render json: { message: "Test delivery queued" }
      end

      private

      def set_endpoint
        @endpoint = current_organization.webhook_endpoints.find(params[:id])
      end

      def endpoint_params
        params.require(:webhook_endpoint).permit(:url, :description, event_types: [])
      end

      def serialize(ep)
        {
          id:              ep.id,
          url:             ep.url,
          event_types:     ep.event_types,
          description:     ep.description,
          active:          ep.disabled_at.nil?,
          disabled_at:     ep.disabled_at&.iso8601,
          created_at:      ep.created_at.iso8601
        }
      end
    end
  end
end
