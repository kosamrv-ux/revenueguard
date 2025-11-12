# frozen_string_literal: true

class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # Enforce organization scoping on all subclasses that have an organization_id column.
  # Usage in controllers: set Current.organization after JWT validation, then all
  # queries on organization-scoped models automatically filter by that org.
  def self.org_scoped
    if column_names.include?("organization_id")
      where(organization_id: Current.organization.id)
    else
      all
    end
  end
end
