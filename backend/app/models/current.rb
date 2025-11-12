# frozen_string_literal: true

# Thread-local request context, set by ApplicationController#set_current_attributes.
# Provides Current.organization and Current.user throughout the request lifecycle.
class Current < ActiveSupport::CurrentAttributes
  attribute :organization, :user, :request_id
end
