# frozen_string_literal: true

module Api
  module V1
    # AuditLogsController — read-only endpoint exposing the org's audit trail
    # to enterprise customers. Supports cursor-based pagination and filtering
    # by actor, resource type, action, and date range.
    class AuditLogsController < ApplicationController
      before_action :authenticate_user!
      before_action :require_org_admin!

      PER_PAGE = 50

      # GET /api/v1/organizations/:organization_id/audit_logs
      def index
        logs = scoped_logs.order(created_at: :desc)
        logs = apply_filters(logs)
        logs = apply_cursor(logs)

        page       = logs.limit(PER_PAGE + 1).to_a
        has_more   = page.size > PER_PAGE
        records    = page.first(PER_PAGE)
        next_cursor = has_more ? encode_cursor(records.last) : nil

        render json: {
          data:       records.map { serialize(_1) },
          pagination: {
            has_more:    has_more,
            next_cursor:
          }
        }
      end

      # GET /api/v1/organizations/:organization_id/audit_logs/:id
      def show
        log = scoped_logs.find(params[:id])
        render json: { data: serialize(log) }
      end

      private

      def scoped_logs
        AuditLog.for_org(current_organization.id)
      end

      def apply_filters(scope)
        scope = scope.where(actor_id: params[:actor_id])          if params[:actor_id].present?
        scope = scope.where(resource_type: params[:resource_type]) if params[:resource_type].present?
        scope = scope.where(action: params[:action])              if params[:action].present?
        scope = scope.where("created_at >= ?", Time.zone.parse(params[:from])) if params[:from].present?
        scope = scope.where("created_at <= ?", Time.zone.parse(params[:to]))   if params[:to].present?
        scope
      end

      def apply_cursor(scope)
        return scope unless params[:cursor].present?

        ts = decode_cursor(params[:cursor])
        scope.where("created_at < ?", ts)
      end

      def encode_cursor(record)
        Base64.strict_encode64(record.created_at.iso8601(6))
      end

      def decode_cursor(cursor)
        Time.iso8601(Base64.strict_decode64(cursor))
      end

      def serialize(log)
        {
          id:            log.id,
          action:        log.action,
          actor:         { id: log.actor_id, email: log.actor_email },
          resource_type: log.resource_type,
          resource_id:   log.resource_id,
          changes:       log.changes_json,
          ip_address:    log.ip_address,
          user_agent:    log.user_agent,
          created_at:    log.created_at.iso8601
        }
      end
    end
  end
end
