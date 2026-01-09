# frozen_string_literal: true

# RevenueStreamImporter processes bulk CSV/JSON uploads of revenue stream
# definitions and validates each row before persistence.
#
# Supported input format (array of hashes):
#   name, stream_type, currency, billing_interval, threshold_pct, metadata
#
# Validation rules:
#   - name must be unique within the organization
#   - stream_type must be one of: subscription, one_time, usage_based, metered
#   - currency must be a valid ISO 4217 code
#   - billing_interval: monthly, quarterly, annual (required unless one_time)
#   - threshold_pct: 0–100 (anomaly alert threshold as % deviation)
class RevenueStreamImporter
  VALID_TYPES     = %w[subscription one_time usage_based metered].freeze
  VALID_INTERVALS = %w[monthly quarterly annual].freeze
  VALID_CURRENCIES = %w[USD EUR GBP CAD AUD JPY SGD SEK DKK NOK CHF].freeze

  ImportResult = Struct.new(:created, :updated, :skipped, :errors, keyword_init: true)

  def initialize(organization:, rows:, updated_by:)
    @organization = organization
    @rows         = rows
    @updated_by   = updated_by
  end

  def call
    created  = 0
    updated  = 0
    skipped  = 0
    errors   = []

    @rows.each_with_index do |row, idx|
      line = idx + 1
      validation = validate_row(row, line)
      unless validation[:valid]
        errors << validation[:error]
        next
      end

      existing = @organization.revenue_streams.find_by(name: row[:name])

      if existing
        if existing.update(stream_attrs(row))
          updated += 1
        else
          errors << { line: line, name: row[:name], message: existing.errors.full_messages.join(", ") }
        end
      else
        stream = @organization.revenue_streams.build(stream_attrs(row))
        if stream.save
          created += 1
        else
          errors << { line: line, name: row[:name], message: stream.errors.full_messages.join(", ") }
        end
      end
    rescue StandardError => e
      errors << { line: line, name: row[:name], message: "Unexpected error: #{e.message}" }
      skipped += 1
    end

    ImportResult.new(created: created, updated: updated, skipped: skipped, errors: errors)
  end

  private

  def validate_row(row, line)
    missing = %i[name stream_type currency].select { |k| row[k].blank? }
    return error(line, row[:name], "Missing required fields: #{missing.join(', ')}") if missing.any?

    unless VALID_TYPES.include?(row[:stream_type])
      return error(line, row[:name], "Invalid stream_type '#{row[:stream_type]}'; must be one of #{VALID_TYPES.join(', ')}")
    end

    unless VALID_CURRENCIES.include?(row[:currency]&.upcase)
      return error(line, row[:name], "Invalid currency '#{row[:currency]}'")
    end

    if row[:stream_type] != "one_time" && !VALID_INTERVALS.include?(row[:billing_interval])
      return error(line, row[:name], "billing_interval required for #{row[:stream_type]} streams")
    end

    if row[:threshold_pct].present?
      pct = row[:threshold_pct].to_f
      return error(line, row[:name], "threshold_pct must be between 0 and 100") unless (0..100).cover?(pct)
    end

    { valid: true }
  end

  def stream_attrs(row)
    {
      name:             row[:name].strip,
      stream_type:      row[:stream_type],
      currency:         row[:currency].upcase,
      billing_interval: row[:billing_interval],
      threshold_pct:    row[:threshold_pct]&.to_f || 20.0,
      metadata:         row[:metadata] || {}
    }
  end

  def error(line, name, message)
    { valid: false, error: { line: line, name: name, message: message } }
  end
end
