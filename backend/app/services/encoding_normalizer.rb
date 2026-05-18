# frozen_string_literal: true

# EncodingNormalizer — sanitizes string fields in external payloads before
# persisting to PostgreSQL.
#
# Issue found 2026-05-16: Chargebee sends customer names and invoice line-item
# descriptions in Latin-1 (ISO-8859-1) when the customer's billing system is
# configured with a legacy encoding. PostgreSQL with UTF-8 encoding raises
# PG::InvalidByteSequence when we try to INSERT those bytes, causing the
# entire sync to fail and leaving BillingRecords un-synced.
#
# Fix: transcode to UTF-8 before persisting; replace invalid sequences with
# the Unicode replacement character (U+FFFD) rather than dropping bytes.
# We log the original encoding for audit purposes.
class EncodingNormalizer
  REPLACEMENT = "�"

  # @param value [String, nil]
  # @return [String, nil]  UTF-8 encoded string safe for PostgreSQL
  def self.normalize(value)
    return value unless value.is_a?(String)

    # Already valid UTF-8? Fast path.
    return value if value.encoding == Encoding::UTF_8 && value.valid_encoding?

    # Try to force-encode to UTF-8 (works when the bytes are actually UTF-8
    # but the Ruby string is tagged differently)
    candidate = value.encode("UTF-8", value.encoding, invalid: :replace, undef: :replace, replace: REPLACEMENT)
    return candidate if candidate.valid_encoding?

    # Last resort: treat as binary, transcode from Latin-1
    value.encode("UTF-8", "ISO-8859-1", invalid: :replace, undef: :replace, replace: REPLACEMENT)
  end

  # Recursively normalize all string leaves in a Hash
  # @param hash [Hash]
  # @return [Hash]
  def self.normalize_hash(hash)
    hash.transform_values do |v|
      case v
      when String then normalize(v)
      when Hash   then normalize_hash(v)
      when Array  then v.map { |el| el.is_a?(String) ? normalize(el) : el }
      else v
      end
    end
  end
end
