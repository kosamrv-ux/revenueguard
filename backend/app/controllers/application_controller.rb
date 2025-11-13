# frozen_string_literal: true

class ApplicationController < ActionController::API
  include Pundit::Authorization

  before_action :authenticate_user!
  before_action :set_current_attributes

  rescue_from ActiveRecord::RecordNotFound,    with: :not_found
  rescue_from ActiveRecord::RecordInvalid,     with: :unprocessable_entity
  rescue_from Pundit::NotAuthorizedError,      with: :forbidden
  rescue_from ActionController::ParameterMissing, with: :bad_request

  private

  def set_current_attributes
    Current.user = current_user
    Current.request_id = request.request_id
  end

  def authorize_organization!
    org = Organization.find(params[:organization_id])
    unless org.member?(current_user)
      raise Pundit::NotAuthorizedError, "You are not a member of this organization"
    end
    Current.organization = org
    org
  end

  # ---------------------------------------------------------------
  # Error response helpers
  # ---------------------------------------------------------------

  def not_found(exception)
    render json: {
      error: {
        code: "NOT_FOUND",
        message: exception.message
      }
    }, status: :not_found
  end

  def unprocessable_entity(exception)
    render json: {
      error: {
        code: "VALIDATION_ERROR",
        message: exception.message,
        details: exception.record.errors.map { |e| { field: e.attribute, message: e.message } }
      }
    }, status: :unprocessable_entity
  end

  def forbidden(exception)
    render json: {
      error: {
        code: "FORBIDDEN",
        message: exception.message
      }
    }, status: :forbidden
  end

  def bad_request(exception)
    render json: {
      error: {
        code: "BAD_REQUEST",
        message: exception.message
      }
    }, status: :bad_request
  end

  def render_success(data:, meta: {}, status: :ok)
    render json: { data: data, meta: meta }, status: status
  end

  def render_collection(resources:, serializer:, meta: {})
    render json: {
      data: resources.map { |r| serializer.new(r).serializable_hash[:data] },
      meta: meta
    }
  end
end
