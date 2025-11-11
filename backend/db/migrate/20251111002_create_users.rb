# frozen_string_literal: true

class CreateUsers < ActiveRecord::Migration[8.0]
  def change
    create_table :users do |t|
      # Devise core
      t.string :email,              null: false, default: ""
      t.string :encrypted_password, null: false, default: ""

      # Names
      t.string :first_name, null: false
      t.string :last_name,  null: false

      # Recoverable
      t.string   :reset_password_token
      t.datetime :reset_password_sent_at

      # Rememberable
      t.datetime :remember_created_at

      # Trackable
      t.integer  :sign_in_count,      null: false, default: 0
      t.datetime :current_sign_in_at
      t.datetime :last_sign_in_at
      t.inet     :current_sign_in_ip
      t.inet     :last_sign_in_ip

      # JWT revocation (devise-jwt jti strategy)
      t.string :jti, null: false

      # Confirmable
      t.string   :confirmation_token
      t.datetime :confirmed_at
      t.datetime :confirmation_sent_at
      t.string   :unconfirmed_email

      t.timestamps null: false
    end

    add_index :users, :email,                  unique: true
    add_index :users, :reset_password_token,   unique: true
    add_index :users, :confirmation_token,     unique: true
    add_index :users, :jti,                    unique: true
  end
end
