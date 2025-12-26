# frozen_string_literal: true

module Api
  module V1
    # Base controller for all v1 API endpoints.
    # Inherits authentication and organization scoping from ApplicationController.
    # Subclasses may override authorize_organization! to relax permissions for
    # read-only analyst roles.
    class BaseController < ApplicationController
    end
  end
end
