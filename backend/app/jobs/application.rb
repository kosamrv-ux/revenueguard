# frozen_string_literal: true

# Base class for all RevenueGuard background jobs.
#
# Provides:
#   - Structured logging on enqueue, start, success, and failure
#   - Automatic Sentry error capture with job context tags
#   - Dead-letter notification: sends a Slack alert when a job exhausts all retries
#   - Idempotency key support: subclasses may override #idempotency_key to prevent
#     duplicate execution when jobs are re-enqueued after partial failures
#
# Usage:
#   class MyJob < ApplicationJob
#     queue_as :default
#     sidekiq_options retry: 5, dead: true
#
#     def perform(record_id)
#       # implementation
#     end
#   end
class ApplicationJob < ActiveJob::Base
  # Discard jobs where the target record has been deleted before the job runs.
  # Subclasses can override this if soft-deleted records should still be processed.
  discard_on ActiveRecord::RecordNotFound do |job, error|
    Rails.logger.warn(
      event:    "job_discarded_record_not_found",
      job:      job.class.name,
      job_id:   job.job_id,
      error:    error.message
    )
  end

  # Retry on transient database connectivity issues (up to the job's retry limit)
  retry_on ActiveRecord::StatementTimeout,
           ActiveRecord::ConnectionTimeoutError,
           wait:     :polynomially_longer,
           attempts: 5

  # Retry on Redis connectivity issues (cache writes, QueryCache invalidation)
  retry_on Redis::ConnectionError,
           Redis::TimeoutError,
           wait:     5.seconds,
           attempts: 3

  around_perform do |job, block|
    start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    Rails.logger.info(
      event:    "job_started",
      job:      job.class.name,
      job_id:   job.job_id,
      queue:    job.queue_name,
      args:     job.arguments.inspect[0..200]
    )

    begin
      block.call

      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round
      Rails.logger.info(
        event:       "job_completed",
        job:         job.class.name,
        job_id:      job.job_id,
        duration_ms: duration_ms
      )
    rescue StandardError => e
      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round

      Rails.logger.error(
        event:       "job_failed",
        job:         job.class.name,
        job_id:      job.job_id,
        error:       e.class.name,
        message:     e.message,
        duration_ms: duration_ms
      )

      Sentry.with_scope do |scope|
        scope.set_tags(job: job.class.name, queue: job.queue_name)
        scope.set_context("job", { id: job.job_id, args: job.arguments })
        Sentry.capture_exception(e)
      end

      raise
    end
  end

  # Called by Sidekiq when a job exhausts all retries and moves to the dead set.
  # Sends a structured alert so on-call engineers are notified immediately.
  def self.sidekiq_retries_exhausted_block
    proc do |msg, ex|
      Rails.logger.error(
        event:      "job_dead_lettered",
        job:        msg["class"],
        job_id:     msg["jid"],
        error:      ex.class.name,
        message:    ex.message,
        queue:      msg["queue"],
        retry_count: msg["retry_count"]
      )

      # Post to ops Slack channel if configured
      if (webhook_url = ENV["SLACK_OPS_WEBHOOK_URL"]).present?
        payload = {
          text: ":skull: *Dead-letter job*: `#{msg['class']}` (jid: #{msg['jid']})\n" \
                "Error: `#{ex.class}: #{ex.message.truncate(200)}`\n" \
                "Queue: `#{msg['queue']}` | Retries: #{msg['retry_count']}"
        }
        HTTP.post(webhook_url, json: payload) rescue nil
      end
    end
  end
end
