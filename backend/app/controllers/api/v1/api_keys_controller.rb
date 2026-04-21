# frozen_string_literal: true

module Api
  module V1
    class ApiKeysController < ApplicationController
      before_action :authenticate_user!
      before_action :require_org_admin!
      before_action :set_api_key, only: %i[show revoke rotate]

      # GET /api/v1/organizations/:organization_id/api_keys
      def index
        keys = current_organization.api_keys.active.order(created_at: :desc)
        render json: { data: keys.map { serialize(_1) } }
      end

      # POST /api/v1/organizations/:organization_id/api_keys
      def create
        key = current_organization.api_keys.build(api_key_params)
        key.created_by = current_user

        if key.save
          # raw_token is only accessible immediately after save
          render json: {
            data:      serialize(key),
            raw_token: key.raw_token  # shown once, never again
          }, status: :created
        else
          render json: { errors: key.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # GET /api/v1/organizations/:organization_id/api_keys/:id
      def show
        render json: { data: serialize(@api_key) }
      end

      # DELETE /api/v1/organizations/:organization_id/api_keys/:id
      def revoke
        @api_key.revoke!
        head :no_content
      end

      # POST /api/v1/organizations/:organization_id/api_keys/:id/rotate
      def rotate
        new_key = @api_key.rotate!
        render json: {
          data:      serialize(new_key),
          raw_token: new_key.raw_token
        }, status: :created
      end

      private

      def set_api_key
        @api_key = current_organization.api_keys.find(params[:id])
      end

      def api_key_params
        params.require(:api_key).permit(:name, :expires_at, scopes: [])
      end

      def serialize(key)
        {
          id:           key.id,
          name:         key.name,
          token_hint:   "...#{key.token_hint}",
          scopes:       JSON.parse(key.scopes || "[]"),
          active:       key.active?,
          last_used_at: key.last_used_at&.iso8601,
          expires_at:   key.expires_at&.iso8601,
          revoked_at:   key.revoked_at&.iso8601,
          created_at:   key.created_at.iso8601
        }
      end
    end
  end
end
