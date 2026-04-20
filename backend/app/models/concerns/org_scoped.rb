# frozen_string_literal: true

# OrgScoped — mixin for every model that belongs to an Organization.
#
# Adds:
#   * A required `belongs_to :organization` association.
#   * A default scope that gates all queries to the current tenant when
#     `Current.organization` is set (populated by ApplicationController before
#     every API action).
#   * `accessible_by_org(org)` convenience scope for cross-tenant admin queries.
#
# Usage:
#   class BillingRecord < ApplicationRecord
#     include OrgScoped
#   end
module OrgScoped
  extend ActiveSupport::Concern

  included do
    belongs_to :organization

    default_scope { where(organization: Current.organization) if Current.organization }

    scope :accessible_by_org, ->(org) { unscoped.where(organization: org) }
    scope :for_org, ->(org_id) { unscoped.where(organization_id: org_id) }
  end

  class_methods do
    # Bypass the default tenant scope for a single block — use sparingly
    # (admin tasks, background jobs).
    def unscoped_for_all_orgs(&block)
      unscoped(&block)
    end
  end
end
