# frozen_string_literal: true

class Membership < ApplicationRecord
  # ---------------------------------------------------------------
  # Associations
  # ---------------------------------------------------------------
  belongs_to :organization
  belongs_to :user
  belongs_to :invited_by, class_name: "User", optional: true, foreign_key: :invited_by_id

  # ---------------------------------------------------------------
  # Validations
  # ---------------------------------------------------------------
  validates :role, presence: true, inclusion: { in: %w[owner analyst viewer] }
  validates :user_id, uniqueness: { scope: :organization_id, message: "is already a member of this organization" }
  validate  :organization_must_have_at_least_one_owner, on: :update, if: :role_changed_from_owner?

  # ---------------------------------------------------------------
  # Scopes
  # ---------------------------------------------------------------
  scope :owners,   -> { where(role: "owner") }
  scope :analysts, -> { where(role: "analyst") }
  scope :viewers,  -> { where(role: "viewer") }
  scope :accepted, -> { where.not(accepted_at: nil) }
  scope :pending,  -> { where(accepted_at: nil) }

  # ---------------------------------------------------------------
  # Instance Methods
  # ---------------------------------------------------------------

  def accept!
    update!(accepted_at: Time.current)
  end

  def accepted?
    accepted_at.present?
  end

  def pending?
    accepted_at.nil?
  end

  def owner?
    role == "owner"
  end

  def can_edit?
    role.in?(%w[owner analyst])
  end

  private

  def role_changed_from_owner?
    role_was == "owner" && role != "owner"
  end

  def organization_must_have_at_least_one_owner
    remaining_owners = organization.memberships.owners.where.not(id: id).count
    return if remaining_owners.positive?

    errors.add(:role, "cannot be changed — organization must have at least one owner")
  end
end
