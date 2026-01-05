# frozen_string_literal: true

# Authorization policy for BillingRecord records.
# Billing records are immutable once ingested; no create/update/destroy
# through the API — mutations happen only via Kafka consumers.
class BillingRecordPolicy < ApplicationPolicy
  def index? = viewer_or_above?
  def show?  = viewer_or_above?

  # Audit action is analyst-level to prevent viewer over-exposure
  def audit? = analyst_or_above?

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(organization: Current.organization)
    end
  end
end
