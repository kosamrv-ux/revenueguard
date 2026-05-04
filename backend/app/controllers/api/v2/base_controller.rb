# frozen_string_literal: true

module Api
  module V2
    # BaseController — parent for all v2 API controllers.
    #
    # v2 improvements over v1:
    #   * Envelope: { data:, meta:, links: } instead of flat data key
    #   * Consistent error schema: { errors: [{ code:, title:, detail:, source: }] }
    #   * Deprecation warnings surfaced via X-API-Deprecation header (for v1 proxied responses)
    #   * Structured pagination meta (total_count when affordable, next_cursor, per_page)
    class BaseController < ApplicationController
      API_VERSION = "2"

      before_action :authenticate_user!
      before_action :set_api_version_header

      rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
      rescue_from ActionController::ParameterMissing, with: :render_bad_request

      private

      def set_api_version_header
        response.set_header("X-API-Version", API_VERSION)
      end

      def render_success(data, meta: {}, status: :ok)
        render json: {
          data:,
          meta:  meta.merge(api_version: API_VERSION),
          links: {}
        }, status:
      end

      def render_created(data, meta: {})
        render_success(data, meta:, status: :created)
      end

      def render_errors(errors, status: :unprocessable_entity)
        render json: {
          errors: Array(errors).map { format_error(_1) }
        }, status:
      end

      def render_not_found
        render_errors(
          { code: "not_found", title: "Resource not found", detail: "The requested resource does not exist." },
          status: :not_found
        )
      end

      def render_bad_request(exception)
        render_errors(
          { code: "bad_request", title: "Bad request", detail: exception.message },
          status: :bad_request
        )
      end

      def format_error(err)
        case err
        when String
          { code: "validation_error", title: "Validation failed", detail: err }
        when Hash
          err.reverse_merge(code: "error", title: "Error")
        else
          { code: "error", title: err.to_s }
        end
      end

      def pagination_meta(records, total: nil, per_page: 25, next_cursor: nil)
        {
          per_page:,
          has_more:    next_cursor.present?,
          next_cursor:,
          total_count: total
        }.compact
      end
    end
  end
end
