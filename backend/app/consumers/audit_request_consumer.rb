# frozen_string_literal: true

module Consumers
  # Consumes audit report generation requests from the audit.requests.v1 topic.
  # Allows future services to request audit reports without a direct HTTP call.
  class AuditRequestConsumer < ApplicationConsumer
    def consume
      messages.each do |message|
        payload = message.payload
        next if payload.blank?

        process_audit_request(payload)
      rescue StandardError => e
        Rails.logger.error("[AuditRequestConsumer] Error: #{e.class} — #{e.message}")
      end
    end

    private

    def process_audit_request(payload)
      report_id = payload["audit_report_id"]&.to_i
      return if report_id.nil?

      report = AuditReport.find_by(id: report_id)
      unless report
        Rails.logger.warn("[AuditRequestConsumer] AuditReport #{report_id} not found")
        return
      end

      GenerateAuditReportJob.perform_later(report.id)
      Rails.logger.info("[AuditRequestConsumer] Enqueued generation for report=#{report.id}")
    end
  end
end
