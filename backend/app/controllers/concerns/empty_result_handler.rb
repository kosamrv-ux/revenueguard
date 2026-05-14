# frozen_string_literal: true

# EmptyResultHandler — concern for controllers that need to distinguish between
# "no data exists" and "query returned zero rows" so the frontend can render
# appropriate empty states.
#
# Background: prior to this fix (identified in QA, 2026-05-14), list endpoints
# returned `{ data: [] }` for both an org with no billing records AND an org
# whose records were all outside the requested date range. The frontend showed
# "No data yet" instead of "No records in this period" — causing confusion
# during customer onboarding calls.
module EmptyResultHandler
  extend ActiveSupport::Concern

  # Wraps a scope with empty-state detection.
  # @param filtered_scope [ActiveRecord::Relation]  the scope with all filters applied
  # @param base_scope     [ActiveRecord::Relation]  the scope WITHOUT date/status filters
  # @return [Symbol]  :no_data, :filtered_empty, or :has_results
  def empty_state(filtered_scope, base_scope)
    return :has_results if filtered_scope.exists?
    return :no_data unless base_scope.exists?

    :filtered_empty
  end

  # Build a meta hash that includes empty-state information
  def empty_state_meta(filtered_scope, base_scope)
    state = empty_state(filtered_scope, base_scope)
    {
      empty_state: state,
      empty_reason: case state
                    when :no_data       then "No records have been created yet."
                    when :filtered_empty then "No records match the current filters."
                    else nil
                    end
    }
  end
end
