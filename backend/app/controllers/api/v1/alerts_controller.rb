# frozen_string_literal: true

module Api
  module V1
    class AlertsController < ApplicationController
      include Pagy::Backend

      before_action :authorize_organization!
      before_action :load_alert, only: %i[show resolve]

      def index
        alerts = Current.organization.alerts
          .then { |a| apply_filters(a) }
          .order(created_at: :desc)

        pagy, paginated = pagy(alerts, limit: per_page)

        render json: {
          data: paginated.map { |a| serialize_alert(a) },
          meta: {
            total: pagy.count,
            page: pagy.page,
            per_page: pagy.limit,
            pages: pagy.pages
          }
        }
      end

      def show
        render json: { data: serialize_alert(@alert, detailed: true) }
      end

      def resolve
        if @alert.status == "resolved"
          render json: {
            error: { code: "CONFLICT", message: "Alert is already resolved" }
          }, status: :conflict
          return
        end

        @alert.resolve!(current_user)
        render json: { data: serialize_alert(@alert) }
      end

      private

      def load_alert
        @alert = Current.organization.alerts.find(params[:id])
      end

      def apply_filters(scope)
        scope = scope.where(status: params[:status]) if params[:status].present?
        scope = scope.where(channel: params[:channel]) if params[:channel].present?
        scope
      end

      def per_page
        [[params.fetch(:per_page, 25).to_i, 1].max, 100].min
      end

      def serialize_alert(alert, detailed: false)
        base = {
          id: alert.id,
          type: "alert",
          attributes: {
            channel: alert.channel,
            recipient: alert.recipient,
            subject: alert.subject,
            status: alert.status,
            dispatched_at: alert.dispatched_at&.iso8601,
            resolved_at: alert.resolved_at&.iso8601,
            correlation_id: alert.correlation_id,
            retry_count: alert.retry_count,
            created_at: alert.created_at.iso8601,
            anomaly_detection_id: alert.anomaly_detection_id
          }
        }

        base[:attributes][:error_message] = alert.error_message if detailed
        base
      end
    end
  end
end
