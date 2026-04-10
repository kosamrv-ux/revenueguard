# frozen_string_literal: true

# PaginationHelpers provides a unified pagination interface for API controllers,
# supporting both offset (Pagy) and cursor-based pagination.
#
# Extracted from AnomaliesController and BillingRecordsController in April 2026
# to eliminate duplicated cursor encode/decode logic across 4 controllers.
#
# Usage:
#   class MyController < BaseController
#     include PaginationHelpers
#
#     def index
#       scope = MyModel.where(...)
#       render_paginated(scope, serializer: :serialize_record)
#     end
#   end
#
# The method automatically selects cursor vs offset pagination based on the
# presence of the ?cursor= param.
module PaginationHelpers
  extend ActiveSupport::Concern

  included do
    include Pagy::Backend
  end

  # Render a paginated collection with automatic strategy selection.
  #
  # @param scope         [ActiveRecord::Relation]
  # @param serializer    [Symbol]  Name of a private method that serializes one record
  # @param cursor_column [Symbol]  Column used as the cursor sort key (default: :created_at)
  # @param cursor_id     [Boolean] Whether to include :id as a tiebreaker in the cursor
  # @param meta_extras   [Hash]    Additional metadata to merge into the response meta
  def render_paginated(scope, serializer:, cursor_column: :created_at, cursor_id: true, meta_extras: {})
    if params[:cursor].present?
      render_cursor_paginated(scope, serializer: serializer, column: cursor_column, meta_extras: meta_extras)
    else
      render_offset_paginated(scope, serializer: serializer, cursor_column: cursor_column,
                              cursor_id: cursor_id, meta_extras: meta_extras)
    end
  end

  private

  def render_offset_paginated(scope, serializer:, cursor_column:, cursor_id:, meta_extras:)
    pagy, records = pagy(scope, limit: per_page_limit)

    render json: {
      data: records.map { |r| send(serializer, r) },
      meta: {
        total:       pagy.count,
        page:        pagy.page,
        per_page:    pagy.limit,
        pages:       pagy.pages,
        next_cursor: records.any? ? encode_cursor(records.last, cursor_column, cursor_id) : nil
      }.merge(meta_extras)
    }
  end

  def render_cursor_paginated(scope, serializer:, column:, meta_extras:)
    limit    = per_page_limit
    decoded  = decode_cursor(params[:cursor])
    return if performed?   # decode_cursor may have rendered an error

    # Keyset filter: fetch records before the cursor position (desc order assumed)
    filtered = scope.where(
      "(#{column}, id) < (?, ?)",
      decoded[:timestamp],
      decoded[:id]
    ).limit(limit + 1)

    records  = filtered.to_a
    has_more = records.size > limit
    records  = records.first(limit)

    render json: {
      data: records.map { |r| send(serializer, r) },
      meta: {
        has_more:    has_more,
        next_cursor: has_more ? encode_cursor(records.last, column, true) : nil,
        per_page:    limit
      }.merge(meta_extras)
    }
  end

  def encode_cursor(record, column, include_id)
    return nil unless record

    data = { ts: record.public_send(column).iso8601(6) }
    data[:id] = record.id if include_id
    Base64.strict_encode64(JSON.generate(data))
  end

  def decode_cursor(token)
    data = JSON.parse(Base64.strict_decode64(token))
    { timestamp: data["ts"], id: data["id"]&.to_i || 0 }
  rescue JSON::ParserError, ArgumentError
    render json: {
      error: { code: "INVALID_CURSOR", message: "Cursor token is malformed or expired." }
    }, status: :bad_request
    nil
  end

  def per_page_limit
    [[params.fetch(:per_page, 25).to_i, 1].max, 100].min
  end
end
