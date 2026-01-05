# frozen_string_literal: true

# Authorization policy for AnomalyDetection records.
#
# Role matrix:
#   viewer  — can read anomalies, cannot mutate
#   analyst — can acknowledge and mark false positives
#   owner   — full access including bulk operations
class AnomalyDetectionPolicy < ApplicationPolicy
  def index?  = viewer_or_above?
  def show?   = viewer_or_above?

  # Analysts can action anomalies; viewers are read-only
  def acknowledge?         = analyst_or_above?
  def mark_false_positive? = analyst_or_above?

  # Only owners can permanently delete or bulk-dismiss
  def destroy? = owner?
  def bulk_dismiss? = owner?

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(organization: Current.organization)
    end
  end
end
