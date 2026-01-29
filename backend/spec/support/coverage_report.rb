# frozen_string_literal: true

# CI coverage reporting helper.
# Parses the SimpleCov JSON output and prints a summary to STDOUT.
# Called from the CI `after_script` or a Rake task.
#
# Usage: ruby spec/support/coverage_report.rb
#   or   bundle exec rake coverage:report

if ENV["CI"]
  require "json"

  coverage_path = File.expand_path("../../coverage/.resultset.json", __dir__)

  unless File.exist?(coverage_path)
    puts "[coverage] No coverage data found at #{coverage_path}"
    exit 0
  end

  data    = JSON.parse(File.read(coverage_path))
  result  = data.values.first&.dig("coverage") || {}

  total_lines   = 0
  covered_lines = 0

  result.each_value do |file_data|
    lines = file_data.is_a?(Hash) ? file_data["lines"] : file_data
    next unless lines.is_a?(Array)

    relevant = lines.compact
    total_lines   += relevant.size
    covered_lines += relevant.count { |hits| hits.to_i > 0 }
  end

  pct = total_lines.positive? ? (covered_lines.to_f / total_lines * 100).round(1) : 0.0

  puts "[coverage] #{covered_lines}/#{total_lines} lines covered (#{pct}%)"
  puts "[coverage] Report: coverage/index.html"

  exit 1 if pct < 80.0
end
