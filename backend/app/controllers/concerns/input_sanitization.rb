# frozen_string_literal: true

# InputSanitization provides parameter validation and sanitization helpers
# used across API controllers.
#
# Goals:
#   1. Reject structurally invalid inputs before they reach service objects
#   2. Strip control characters and null bytes from string parameters
#   3. Enforce allowlists for enum-like parameters (provider, event_type, etc.)
#   4. Validate date ranges so queries don't span unreasonable time windows
#   5. Prevent oversized payloads on free-text fields
#
# Usage:
#   class MyController < BaseController
#     include InputSanitization
#
#     def index
#       validated = validate_pagination_params!
#       safe_query = sanitize_string(params[:q])
#     end
#   end
module InputSanitization
  extend ActiveSupport::Concern

  # Maximum length constants for string inputs
  MAX_QUERY_LENGTH       = 500
  MAX_NOTES_LENGTH       = 5_000
  MAX_DESCRIPTION_LENGTH = 2_000
  MAX_FREE_TEXT_LENGTH   = 10_000

  # Allowed values for enum-type parameters
  ALLOWED_PROVIDERS    = %w[stripe chargebee manual].freeze
  ALLOWED_EVENT_TYPES  = %w[
    invoice.paid invoice.payment_failed
    subscription.created subscription.renewed subscription.deleted
    subscription.cancelled subscription.downgraded subscription.paused
    charge.succeeded charge.failed
    customer.subscription.created customer.subscription.deleted
    refund.created dispute.created
  ].freeze
  ALLOWED_SEVERITIES   = %w[low medium high critical].freeze
  ALLOWED_SORT_COLUMNS = %w[created_at updated_at detected_at event_occurred_at amount_cents].freeze
  ALLOWED_SORT_DIRS    = %w[asc desc].freeze

  # -----------------------------------------------
  # String sanitization
  # -----------------------------------------------

  # Remove null bytes, ASCII control characters (except tab/newline/CR),
  # and leading/trailing whitespace from a string parameter.
  # Returns nil if input is blank after sanitization.
  def sanitize_string(value, max_length: MAX_QUERY_LENGTH)
    return nil if value.nil?

    sanitized = value.to_s
      .gsub(/\x00/, "")                        # null bytes
      .gsub(/[[:cntrl:]]/, "")                 # control characters
      .strip

    if sanitized.length > max_length
      render_validation_error("Parameter exceeds maximum length of #{max_length} characters")
      return
    end

    sanitized.presence
  end

  # Sanitize a notes/free-text field — allows newlines, strips dangerous chars.
  def sanitize_notes(value)
    return nil if value.nil?

    value.to_s
      .gsub(/\x00/, "")
      .gsub(/[^\P{C}\t\n\r]/u, "")   # Allow tab, newline, CR; strip other control chars
      .strip
      .then { |s| s.length > MAX_NOTES_LENGTH ? s.first(MAX_NOTES_LENGTH) : s }
      .presence
  end

  # -----------------------------------------------
  # Enum parameter validation
  # -----------------------------------------------

  def validate_provider_param(value)
    return nil if value.blank?
    unless ALLOWED_PROVIDERS.include?(value)
      render_validation_error("Invalid provider '#{value}'. Allowed: #{ALLOWED_PROVIDERS.join(', ')}")
      return :invalid
    end
    value
  end

  def validate_severity_param(value)
    return nil if value.blank?
    severities = value.split(",").map(&:strip)
    invalid = severities - ALLOWED_SEVERITIES
    unless invalid.empty?
      render_validation_error("Invalid severity '#{invalid.join(', ')}'. Allowed: #{ALLOWED_SEVERITIES.join(', ')}")
      return :invalid
    end
    severities
  end

  def validate_sort_params(column_param, direction_param)
    column    = column_param.presence || "created_at"
    direction = direction_param.presence || "desc"

    unless ALLOWED_SORT_COLUMNS.include?(column)
      render_validation_error("Invalid sort column '#{column}'")
      return :invalid
    end

    unless ALLOWED_SORT_DIRS.include?(direction.downcase)
      render_validation_error("Invalid sort direction '#{direction}'")
      return :invalid
    end

    { column: column, direction: direction.downcase }
  end

  # -----------------------------------------------
  # Date range validation
  # -----------------------------------------------

  # Parse and validate a date range from :from and :to params.
  # Returns a hash {from:, to:} or renders a 422 and returns nil.
  #
  # Max range enforced to prevent full-table queries:
  #   - Standard queries:  1 year
  #   - Audit reports:     3 years
  def validate_date_range!(max_days: 365)
    from_raw = params[:from]
    to_raw   = params[:to]

    return { from: nil, to: nil } if from_raw.blank? && to_raw.blank?

    from = parse_date_param(:from, from_raw)
    to   = parse_date_param(:to,   to_raw)
    return nil if from.nil? || to.nil?   # render already called

    if from > to
      render_validation_error("'from' must be before 'to'")
      return nil
    end

    span_days = (to.to_date - from.to_date).to_i
    if span_days > max_days
      render_validation_error("Date range cannot exceed #{max_days} days (requested #{span_days} days)")
      return nil
    end

    { from: from, to: to }
  end

  # -----------------------------------------------
  # Pagination validation
  # -----------------------------------------------

  def validate_pagination_params!
    page     = params.fetch(:page, 1).to_i
    per_page = params.fetch(:per_page, 25).to_i

    if page < 1 || page > 10_000
      render_validation_error("'page' must be between 1 and 10,000")
      return nil
    end

    per_page = per_page.clamp(1, 100)
    { page: page, per_page: per_page }
  end

  # -----------------------------------------------
  # UUID validation
  # -----------------------------------------------

  UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  def validate_uuid_param(key)
    value = params[key]
    return nil if value.blank?

    unless value.match?(UUID_PATTERN)
      render_validation_error("'#{key}' must be a valid UUID")
      return :invalid
    end

    value
  end

  # -----------------------------------------------
  # Positive integer validation
  # -----------------------------------------------

  def validate_positive_integer(key, max: 1_000_000_000)
    value = params[key]
    return nil if value.blank?

    int = Integer(value, 10, exception: false)
    if int.nil? || int <= 0 || int > max
      render_validation_error("'#{key}' must be a positive integer ≤ #{max}")
      return :invalid
    end

    int
  rescue ArgumentError
    render_validation_error("'#{key}' is not a valid integer")
    :invalid
  end

  private

  def parse_date_param(key, raw)
    Time.zone.parse(raw.to_s)
  rescue ArgumentError, TypeError
    render_validation_error("'#{key}' is not a valid ISO 8601 date-time: #{raw.inspect}")
    nil
  end

  def render_validation_error(message)
    render json: {
      error: { code: "VALIDATION_ERROR", message: message }
    }, status: :unprocessable_entity
  end
end
