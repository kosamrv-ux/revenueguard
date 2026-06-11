# frozen_string_literal: true

module Api
  module V2
    # RevenueStreamsController v2
    #
    # v2 changes vs v1:
    #   * Response wrapped in { data:, meta:, links: }
    #   * `workspace` nested object included if workspace_id is set
    #   * `health_score` computed field based on recent anomaly rate
    #   * Sorting options: name, mrr_desc, anomaly_count_desc
    class RevenueStreamsController < BaseController
      PER_PAGE = 30

      before_action :set_stream, only: %i[show update destroy]

      # GET /api/v2/organizations/:organization_id/revenue_streams
      def index
        scope = current_organization.revenue_streams.includes(:workspace)
        scope = apply_filters(scope)
        scope = apply_sort(scope)
        scope = apply_cursor(scope)

        page     = scope.limit(PER_PAGE + 1).to_a
        has_more = page.size > PER_PAGE
        records  = page.first(PER_PAGE)
        next_cursor = has_more ? encode_cursor(records.last) : nil

        render_success(
          records.map { serialize(_1) },
          meta: pagination_meta(records, per_page: PER_PAGE, next_cursor:)
        )
      end

      # GET /api/v2/organizations/:organization_id/revenue_streams/:id
      def show
        render_success(serialize(@stream))
      end

      # POST /api/v2/organizations/:organization_id/revenue_streams
      def create
        stream = current_organization.revenue_streams.build(stream_params)
        if stream.save
          render_created(serialize(stream))
        else
          render_errors(stream.errors.full_messages)
        end
      end

      # PATCH /api/v2/organizations/:organization_id/revenue_streams/:id
      def update
        if @stream.update(stream_params)
          render_success(serialize(@stream))
        else
          render_errors(@stream.errors.full_messages)
        end
      end

      # DELETE /api/v2/organizations/:organization_id/revenue_streams/:id
      def destroy
        @stream.destroy!
        head :no_content
      end

      private

      def set_stream
        @stream = current_organization.revenue_streams.includes(:workspace).find(params[:id])
      end

      def stream_params
        params.require(:revenue_stream).permit(
          :name, :stream_type, :status, :workspace_id,
          :currency, :description, :billing_provider,
          metadata: {}
        )
      end

      def apply_filters(scope)
        scope = scope.where(status: params[:status])          if params[:status].present?
        scope = scope.where(stream_type: params[:type])       if params[:type].present?
        scope = scope.where(workspace_id: params[:workspace]) if params[:workspace].present?
        scope
      end

      def apply_sort(scope)
        case params[:sort]
        when "name"               then scope.order(name: :asc)
        when "mrr_desc"           then scope.order(current_mrr_cents: :desc)
        when "anomaly_count_desc" then scope.order(recent_anomaly_count: :desc)
        else scope.order(created_at: :desc)
        end
      end

      def apply_cursor(scope)
        return scope unless params[:cursor].present?

        id = Base64.strict_decode64(params[:cursor]).to_i
        scope.where("revenue_streams.id < ?", id)
      end

      def encode_cursor(record)
        Base64.strict_encode64(record.id.to_s)
      end

      def serialize(stream)
        {
          id:               stream.id,
          type:             "revenue_stream",
          name:             stream.name,
          stream_type:      stream.stream_type,
          status:           stream.status,
          currency:         stream.currency,
          description:      stream.description,
          billing_provider: stream.billing_provider,
          workspace: stream.workspace && {
            id:   stream.workspace.id,
            name: stream.workspace.name,
            slug: stream.workspace.slug
          },
          created_at: stream.created_at.iso8601,
          updated_at: stream.updated_at.iso8601
        }
      end
    end
  end
end
