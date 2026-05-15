# frozen_string_literal: true

# TimezoneCoercion — sanitizes and coerces timezone parameters in API requests.
#
# Problem (discovered 2026-05-15):
#   The executive dashboard endpoint accepted a `tz` query param to control
#   date bucketing (e.g., ?tz=America/Chicago). When a client sent an unrecognized
#   timezone string ("CST", "EST-5", "UTC+0"), Time.zone.parse raised
#   ArgumentError which propagated as a 500.
#
#   More subtly, some clients sent "UTC" while others sent "Etc/UTC" — these
#   are technically the same but produced different ActiveSupport::TimeZone
#   lookup results depending on the TZInfo version.
#
# Fix:
#   TzCoercion.coerce normalises the input, falls back to the org's configured
#   timezone, and ultimately falls back to "UTC" if nothing matches.
module TimezoneCoercion
  extend ActiveSupport::Concern

  # Valid timezone or nil; logs a warning if input was present but unrecognised.
  def coerce_timezone(input, fallback: current_organization&.preferred_timezone)
    return fallback_tz(fallback) if input.blank?

    # ActiveSupport name lookup (e.g. "Eastern Time (US & Canada)")
    tz = ActiveSupport::TimeZone[input]
    return tz.name if tz

    # TZInfo canonical name lookup (e.g. "America/New_York")
    begin
      tz = TZInfo::Timezone.get(input)
      # Map TZInfo -> ActiveSupport name
      as_tz = ActiveSupport::TimeZone.all.find { |z| z.tzinfo.canonical_identifier == tz.canonical_identifier }
      return as_tz&.name || fallback_tz(fallback)
    rescue TZInfo::InvalidTimezoneIdentifier
      # fall through
    end

    Rails.logger.warn(
      event:           "unknown_timezone_param",
      input:,
      organization_id: current_organization&.id
    )
    fallback_tz(fallback)
  end

  private

  def fallback_tz(fallback)
    ActiveSupport::TimeZone[fallback]&.name || "UTC"
  end
end
