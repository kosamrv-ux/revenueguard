# frozen_string_literal: true

module Api
  module V1
    class RevenueStreamsController < ApplicationController
      before_action :authorize_organization!
      before_action :load_stream, only: %i[show update destroy]

      def index
        streams = Current.organization.revenue_streams.order(is_primary: :desc, name: :asc)
        render json: {
          data: streams.map { |s| serialize_stream(s) }
        }
      end

      def show
        render json: { data: serialize_stream(@stream) }
      end

      def create
        stream = Current.organization.revenue_streams.build(stream_params)

        if stream.save
          render json: { data: serialize_stream(stream) }, status: :created
        else
          render json: {
            error: {
              code: "VALIDATION_ERROR",
              message: stream.errors.full_messages.first,
              details: stream.errors.map { |e| { field: e.attribute, message: e.message } }
            }
          }, status: :unprocessable_entity
        end
      end

      def update
        if @stream.update(stream_params)
          render json: { data: serialize_stream(@stream) }
        else
          render json: {
            error: {
              code: "VALIDATION_ERROR",
              message: @stream.errors.full_messages.first,
              details: @stream.errors.map { |e| { field: e.attribute, message: e.message } }
            }
          }, status: :unprocessable_entity
        end
      end

      def destroy
        if @stream.is_primary? && Current.organization.revenue_streams.count == 1
          render json: {
            error: { code: "FORBIDDEN", message: "Cannot delete the only primary revenue stream" }
          }, status: :forbidden
          return
        end

        @stream.update!(status: "archived")
        render json: { data: { id: @stream.id, status: "archived" } }
      end

      # POST /api/v1/organizations/:organization_id/revenue_streams/import
      # Accepts an array of stream definition objects and bulk-upserts them.
      def import
        raw_rows = params.require(:streams)
        rows     = raw_rows.map { |r| r.respond_to?(:to_unsafe_h) ? r.to_unsafe_h.symbolize_keys : r.symbolize_keys }

        result = RevenueStreamImporter.new(
          organization: Current.organization,
          rows: rows,
          updated_by: Current.user
        ).call

        render json: {
          data: {
            created: result.created,
            updated: result.updated,
            skipped: result.skipped
          },
          errors: result.errors,
          meta: { total_processed: rows.size }
        }, status: result.errors.any? ? :multi_status : :ok
      end

      private

      def load_stream
        @stream = Current.organization.revenue_streams.find(params[:id])
      end

      def stream_params
        params.require(:revenue_stream).permit(
          :name, :description, :provider, :currency, :is_primary, :status,
          provider_product_ids: [],
          alert_policy: {}
        )
      end

      def serialize_stream(stream)
        {
          id: stream.id,
          type: "revenue_stream",
          attributes: {
            name: stream.name,
            description: stream.description,
            provider: stream.provider,
            currency: stream.currency,
            is_primary: stream.is_primary,
            provider_product_ids: stream.provider_product_ids,
            alert_policy: stream.alert_policy,
            status: stream.status,
            created_at: stream.created_at.iso8601
          }
        }
      end
    end
  end
end
