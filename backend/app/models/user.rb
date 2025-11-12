# frozen_string_literal: true

class User < ApplicationRecord
  # ---------------------------------------------------------------
  # Devise modules
  # ---------------------------------------------------------------
  devise :database_authenticatable,
    :registerable,
    :recoverable,
    :rememberable,
    :trackable,
    :validatable,
    :confirmable,
    :jwt_authenticatable,
    jwt_revocation_strategy: self

  # JWT revocation via JTI claim — rotating jti on sign-out invalidates
  # all existing tokens without maintaining a blocklist table.
  include Devise::JWT::RevocationStrategies::JTIMatcher

  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  has_many :memberships, dependent: :destroy
  has_many :organizations, through: :memberships
  has_many :acknowledged_anomalies, class_name: "AnomalyDetection", foreign_key: :acknowledged_by_id
  has_many :resolved_alerts,        class_name: "Alert",            foreign_key: :resolved_by_id

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :first_name, presence: true, length: { maximum: 100 }
  validates :last_name,  presence: true, length: { maximum: 100 }
  validates :email,      presence: true,
                         uniqueness: { case_sensitive: false },
                         format: { with: URI::MailTo::EMAIL_REGEXP }

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :confirmed, -> { where.not(confirmed_at: nil) }

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def full_name
    "#{first_name} #{last_name}"
  end

  def role_in(organization)
    memberships.find_by(organization: organization)&.role
  end

  def owner_of?(organization)
    role_in(organization) == "owner"
  end

  def analyst_of?(organization)
    %w[owner analyst].include?(role_in(organization))
  end

  # Devise hooks
  def jwt_payload
    { "org_memberships" => memberships.map { |m| { "org_id" => m.organization_id, "role" => m.role } } }
  end
end
