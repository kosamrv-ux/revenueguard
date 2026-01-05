# frozen_string_literal: true

# Authorization policy for AuditReport records.
#
# Audit reports contain sensitive billing reconciliation data.
# Role matrix:
#   viewer  — cannot access audit reports
#   analyst — can read and create
#   owner   — full access
class AuditReportPolicy < ApplicationPolicy
  def index?  = analyst_or_above?
  def show?   = analyst_or_above?
  def create? = analyst_or_above?

  # Only owners can delete audit reports (immutability for compliance)
  def destroy? = owner?

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(organization: Current.organization)
    end
  end
end
