# frozen_string_literal: true

# Base Pundit policy.  All domain policies inherit from here.
# The `record` is expected to belong to an Organization, accessed via
# Current.organization set by ApplicationController#authorize_organization!
class ApplicationPolicy
  attr_reader :user, :record

  def initialize(user, record)
    @user = user
    @record = record
  end

  # Default: deny everything.  Subclasses opt in to specific actions.
  def index?   = false
  def show?    = false
  def create?  = false
  def update?  = false
  def destroy? = false

  class Scope
    def initialize(user, scope)
      @user = user
      @scope = scope
    end

    def resolve
      raise NotImplementedError, "#{self.class}#resolve is not implemented"
    end

    private

    attr_reader :user, :scope
  end

  protected

  # Convenience role helpers
  def member_of_org?
    Current.organization&.member?(user)
  end

  def owner?
    user.owner_of?(Current.organization)
  end

  def analyst_or_above?
    user.analyst_of?(Current.organization)
  end

  def viewer_or_above?
    member_of_org?
  end
end
