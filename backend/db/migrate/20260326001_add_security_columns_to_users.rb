# frozen_string_literal: true

# Adds security-hardening columns to the users table:
#
#   failed_sign_in_count    — Track brute-force attempts in the application layer
#                             (complements Rack::Attack IP-based throttle).
#                             Reset to 0 on successful sign-in.
#
#   locked_at               — Set when failed_sign_in_count exceeds threshold (10).
#                             Unlocked after 30 minutes OR by admin action.
#
#   last_sign_in_at         — Timestamp of last successful authentication.
#                             Shown in security dashboard; used for dormant account detection.
#
#   last_sign_in_ip         — IP of last successful sign-in.
#                             Compared against current request IP; mismatch triggers
#                             AuditLogger warning event.
#
#   password_changed_at     — Timestamp of last password change.
#                             Used to enforce 90-day password expiry on Enterprise plan.
#
#   mfa_enabled             — Whether TOTP MFA is configured for this user.
#                             Required for admin and owner roles on Enterprise orgs (enforced
#                             in OrganizationPolicy).
#
#   mfa_secret_encrypted    — AES-256-GCM encrypted TOTP secret (Rails encrypted attribute).
#                             Never stored in plaintext.
class AddSecurityColumnsToUsers < ActiveRecord::Migration[8.0]
  def change
    change_table :users, bulk: true do |t|
      t.integer  :failed_sign_in_count,  null: false, default: 0
      t.datetime :locked_at
      t.datetime :last_sign_in_at
      t.string   :last_sign_in_ip,       limit: 45   # IPv6 max length
      t.datetime :password_changed_at
      t.boolean  :mfa_enabled,           null: false, default: false
      t.text     :mfa_secret_encrypted
    end

    # Index for dormant account detection queries (find users inactive > 90 days)
    add_index :users, :last_sign_in_at,
      name:    "idx_users_last_sign_in",
      where:   "last_sign_in_at IS NOT NULL",
      order:   { last_sign_in_at: :desc }

    # Index for locked account admin queries
    add_index :users, :locked_at,
      name:  "idx_users_locked",
      where: "locked_at IS NOT NULL"
  end
end
