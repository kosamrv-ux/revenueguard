# frozen_string_literal: true

require "rails_helper"

RSpec.describe EncodingNormalizer do
  describe ".normalize" do
    it "returns nil unchanged" do
      expect(described_class.normalize(nil)).to be_nil
    end

    it "passes through valid UTF-8 unchanged" do
      str = "Hello, World! 🎉"
      expect(described_class.normalize(str)).to eq(str)
    end

    it "transcodes Latin-1 bytes to UTF-8" do
      # "\xE9" is 'é' in Latin-1 (ISO-8859-1)
      latin1 = "\xE9".force_encoding("ISO-8859-1")
      result = described_class.normalize(latin1)
      expect(result.encoding).to eq(Encoding::UTF_8)
      expect(result).to eq("é")
    end

    it "replaces truly invalid bytes with the replacement character" do
      invalid = "\xFF\xFE".force_encoding("UTF-8")
      result  = described_class.normalize(invalid)
      expect(result).to include(EncodingNormalizer::REPLACEMENT)
      expect(result.valid_encoding?).to be true
    end

    it "handles strings already tagged as UTF-8 but with invalid sequences" do
      # Windows-1252 euro sign (\x80) tagged as UTF-8
      bad_utf8 = "\x80".force_encoding("UTF-8")
      result   = described_class.normalize(bad_utf8)
      expect(result.valid_encoding?).to be true
    end
  end

  describe ".normalize_hash" do
    it "normalises all string values recursively" do
      input = {
        name:    "\xE9l\xE8ve".force_encoding("ISO-8859-1"),
        nested:  { description: "\xE0".force_encoding("ISO-8859-1") },
        tags:    ["\xEA".force_encoding("ISO-8859-1")],
        count:   42
      }

      result = described_class.normalize_hash(input)

      expect(result[:name]).to eq("élève")
      expect(result[:nested][:description]).to eq("à")
      expect(result[:tags].first).to eq("ê")
      expect(result[:count]).to eq(42)
    end
  end
end
