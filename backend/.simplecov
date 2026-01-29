# .simplecov — SimpleCov configuration loaded automatically when the gem is required.
# This file is kept separate from spec_helper so CI scripts can adjust thresholds
# independently of the main spec configuration.

SimpleCov.configure do
  # Enforce minimum coverage threshold — CI will fail below this.
  minimum_coverage 80

  # Branch coverage (requires Ruby 2.5+)
  enable_coverage :branch
  minimum_coverage_by_file 60

  # Formatter: output both HTML (for local inspection) and JSON (for CI artifact parsing)
  formatter SimpleCov::Formatter::MultiFormatter.new([
    SimpleCov::Formatter::HTMLFormatter,
    SimpleCov::Formatter::JSONFormatter
  ])

  # Exclude paths that are configuration/boilerplate rather than logic
  add_filter "/spec/"
  add_filter "/config/"
  add_filter "/db/"
  add_filter "/vendor/"

  # Group by domain layer for coverage breakdown in HTML report
  add_group "Models",      "app/models"
  add_group "Controllers", "app/controllers"
  add_group "Services",    "app/services"
  add_group "Jobs",        "app/jobs"
  add_group "Consumers",   "app/consumers"
  add_group "Serializers", "app/serializers"
  add_group "Policies",    "app/policies"
  add_group "Mailers",     "app/mailers"

  # Track files even if no tests exercise them (ensures 0% shows in report)
  track_files "app/**/*.rb"
end
