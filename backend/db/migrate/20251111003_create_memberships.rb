# frozen_string_literal: true

class CreateMemberships < ActiveRecord::Migration[8.0]
  def change
    create_table :memberships do |t|
      t.references :organization, null: false, foreign_key: { on_delete: :cascade }
      t.references :user,         null: false, foreign_key: { on_delete: :cascade }
      t.string  :role,        null: false, default: "viewer"
      t.bigint  :invited_by_id
      t.datetime :invited_at
      t.datetime :accepted_at
      t.timestamps null: false
    end

    add_foreign_key :memberships, :users, column: :invited_by_id, on_delete: :nullify

    add_index :memberships, %i[organization_id user_id], unique: true
    add_index :memberships, :invited_by_id
  end
end
