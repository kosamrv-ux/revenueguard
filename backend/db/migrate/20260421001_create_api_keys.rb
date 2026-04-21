# frozen_string_literal: true

class CreateApiKeys < ActiveRecord::Migration[8.0]
  def change
    create_table :api_keys do |t|
      t.references :organization, null: false, foreign_key: true
      t.references :created_by,   null: false, foreign_key: { to_table: :users }

      t.string :name,         null: false, limit: 100
      t.string :token_digest, null: false         # SHA-256 of raw token
      t.string :token_hint,   null: false, limit: 4  # last 4 chars for UI display
      t.text   :scopes,       default: "[]"          # JSON array of allowed scopes

      t.datetime :last_used_at
      t.datetime :expires_at
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :api_keys, :token_digest, unique: true, name: "idx_api_keys_token_digest_unique"
    add_index :api_keys, %i[organization_id revoked_at], name: "idx_api_keys_org_active"
  end
end
