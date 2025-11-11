require_relative "boot"
require "rails/all"

Bundler.require(*Rails.groups)

module Revenueguard
  class Application < Rails::Application
    config.load_defaults 8.0

    # API-only mode — no cookies, sessions, or view layer
    config.api_only = true

    # Time zone
    config.time_zone = "UTC"
    config.active_record.default_timezone = :utc

    # Active Job backend
    config.active_job.queue_adapter = :sidekiq

    # Logging
    config.log_level = ENV.fetch("LOG_LEVEL", "info").to_sym
    config.log_tags = [:request_id]

    # CORS is handled by rack-cors initializer

    # Eager loading paths
    config.eager_load_paths << Rails.root.join("app/services")
    config.eager_load_paths << Rails.root.join("app/serializers")

    # Generators
    config.generators do |g|
      g.test_framework :rspec
      g.fixture_replacement :factory_bot, dir: "spec/factories"
      g.helper false
      g.assets false
      g.view_specs false
      g.helper_specs false
      g.routing_specs false
    end
  end
end
