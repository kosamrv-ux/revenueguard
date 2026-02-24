# frozen_string_literal: true

# Billable is a model concern extracted from BillingRecord to make the
# currency conversion and amount formatting logic reusable.
#
# Previously these helpers were duplicated between BillingRecord and the
# BillingReconciler service.  Extracting into a concern allows AuditReport
# to use the same formatting when generating PDF exports.
module Billable
  extend ActiveSupport::Concern

  # ISO 4217 currency codes supported by the platform
  SUPPORTED_CURRENCIES = %w[USD EUR GBP CAD AUD JPY SGD SEK DKK NOK CHF].freeze

  # Exchange rates (stored as approximate values for display purposes only;
  # actual settlement amounts always use the provider's reported amounts).
  APPROXIMATE_RATES_TO_USD = {
    "USD" => 1.0,
    "EUR" => 1.09,
    "GBP" => 1.27,
    "CAD" => 0.74,
    "AUD" => 0.65,
    "JPY" => 0.0067,
    "SGD" => 0.74,
    "SEK" => 0.095,
    "DKK" => 0.146,
    "NOK" => 0.093,
    "CHF" => 1.12
  }.freeze

  included do
    validates :currency, inclusion: {
      in: SUPPORTED_CURRENCIES,
      message: "%{value} is not a supported currency"
    }
  end

  # Returns the amount converted to USD for cross-currency comparison.
  # NOT suitable for financial settlement — use provider APIs for that.
  def amount_in_usd
    rate = APPROXIMATE_RATES_TO_USD.fetch(currency, 1.0)
    (amount.to_f * rate).round(2)
  end

  # Returns a formatted string: "$1,234.56" or "€1.234,56"
  def formatted_amount
    format_currency(amount, currency)
  end

  # Returns amount_cents as a decimal (assumes 2-decimal currencies).
  # JPY is an exception with 0 decimal places.
  def amount
    return amount_cents.to_i if currency == "JPY"
    amount_cents.to_f / 100
  end

  private

  def format_currency(value, curr)
    case curr
    when "USD", "CAD", "AUD", "SGD"
      "$#{sprintf('%.2f', value)}"
    when "EUR"
      "€#{sprintf('%.2f', value)}"
    when "GBP"
      "£#{sprintf('%.2f', value)}"
    when "JPY"
      "¥#{value.to_i}"
    when "CHF"
      "CHF #{sprintf('%.2f', value)}"
    else
      "#{curr} #{sprintf('%.2f', value)}"
    end
  end
end
