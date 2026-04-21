# frozen_string_literal: true

# ApiKey — scoped, rotatable API keys for machine-to-machine access.
#
# Keys are stored as a SHA-256 digest; the raw token is returned only once
# at creation time. Clients authenticate by sending the raw token in the
# Authorization: Bearer header; the controller hashes it and looks up the record.
class ApiKey < ApplicationRecord
  belongs_to :organization
  belongs_to :created_by, class_name: "User"

  TOKEN_PREFIX = "rg_live_"
  DIGEST_ALG   = "SHA-256"

  before_create :generate_token

  validates :name,       presence: true, length: { maximum: 100 }
  validates :token_hint, presence: true  # last 4 chars, shown in UI
  validates :token_digest, presence: true, uniqueness: true

  scope :active,   -> { where(revoked_at: nil) }
  scope :revoked,  -> { where.not(revoked_at: nil) }
  scope :expired,  -> { where("expires_at < ?", Time.current) }

  attr_reader :raw_token  # available only during the create request

  # Lookup by raw token (used in authentication middleware)
  def self.authenticate(raw)
    digest = digest_token(raw)
    find_by(token_digest: digest)
  end

  def self.digest_token(raw)
    OpenSSL::Digest.new(DIGEST_ALG).hexdigest(raw)
  end

  def active?
    revoked_at.nil? && !expired?
  end

  def expired?
    expires_at.present? && expires_at < Time.current
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  # Rotate: revoke current key and return a new one with the same metadata.
  def rotate!
    transaction do
      revoke!
      self.class.create!(
        organization: organization,
        created_by:   created_by,
        name:         "#{name} (rotated #{Date.current})",
        scopes:       scopes,
        expires_at:   expires_at
      )
    end
  end

  private

  def generate_token
    raw = "#{TOKEN_PREFIX}#{SecureRandom.hex(24)}"
    @raw_token     = raw
    self.token_digest = self.class.digest_token(raw)
    self.token_hint   = raw.last(4)
  end
end
