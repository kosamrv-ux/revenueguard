# frozen_string_literal: true

module Api
  module V1
    class WorkspacesController < ApplicationController
      before_action :authenticate_user!
      before_action :require_org_admin!, only: %i[create update destroy archive]
      before_action :set_workspace, only: %i[show update destroy archive]

      # GET /api/v1/organizations/:organization_id/workspaces
      def index
        workspaces = current_organization.workspaces.active.order(:name)
        render json: { data: workspaces.map { serialize(_1) } }
      end

      # POST /api/v1/organizations/:organization_id/workspaces
      def create
        workspace = current_organization.workspaces.build(workspace_params)
        if workspace.save
          render json: { data: serialize(workspace) }, status: :created
        else
          render json: { errors: workspace.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # GET /api/v1/organizations/:organization_id/workspaces/:id
      def show
        render json: { data: serialize(@workspace) }
      end

      # PATCH /api/v1/organizations/:organization_id/workspaces/:id
      def update
        if @workspace.update(workspace_params)
          render json: { data: serialize(@workspace) }
        else
          render json: { errors: @workspace.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/organizations/:organization_id/workspaces/:id
      def destroy
        if @workspace.revenue_streams.exists? || @workspace.billing_records.exists?
          render json: {
            errors: ["Workspace has associated resources. Archive it instead or reassign resources first."]
          }, status: :unprocessable_entity
          return
        end
        @workspace.destroy!
        head :no_content
      end

      # POST /api/v1/organizations/:organization_id/workspaces/:id/archive
      def archive
        @workspace.archive!
        render json: { data: serialize(@workspace) }
      end

      private

      def set_workspace
        @workspace = current_organization.workspaces.find(params[:id])
      end

      def workspace_params
        params.require(:workspace).permit(:name, :slug, :description)
      end

      def serialize(ws)
        {
          id:          ws.id,
          name:        ws.name,
          slug:        ws.slug,
          description: ws.description,
          active:      ws.active?,
          archived_at: ws.archived_at&.iso8601,
          created_at:  ws.created_at.iso8601
        }
      end
    end
  end
end
