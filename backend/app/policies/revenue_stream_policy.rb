# frozen_string_literal: true

# Authorization policy for RevenueStream records.
class RevenueStreamPolicy < ApplicationPolicy
  def index?  = viewer_or_above?
  def show?   = viewer_or_above?
  def create? = analyst_or_above?
  def update? = analyst_or_above?
  def destroy? = owner?

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(organization: Current.organization)
    end
  end
end
