# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Revenue Streams endpoints", type: :request do
  include_context "authenticated org"

  describe "GET /api/v1/organizations/:id/revenue_streams" do
    let!(:active_stream)   { create(:revenue_stream, organization: organization, status: "active") }
    let!(:archived_stream) { create(:revenue_stream, organization: organization, status: "archived") }

    it "returns 200 with active streams" do
      get "/api/v1/organizations/#{organization.id}/revenue_streams",
        headers: headers

      expect(response).to have_http_status(:ok)
      ids = response.parsed_body["data"].map { |s| s["id"] }
      expect(ids).to include(active_stream.id)
    end

    it "returns 401 without authentication" do
      get "/api/v1/organizations/#{organization.id}/revenue_streams"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /api/v1/organizations/:id/revenue_streams" do
    let(:valid_params) do
      {
        revenue_stream: {
          name: "New SaaS Plan",
          provider: "stripe",
          currency: "USD",
          status: "active"
        }
      }
    end

    context "as an analyst" do
      include_context "authenticated analyst"

      it "creates a new revenue stream" do
        expect {
          post "/api/v1/organizations/#{organization.id}/revenue_streams",
            params: valid_params.to_json,
            headers: headers
        }.to change(RevenueStream, :count).by(1)

        expect(response).to have_http_status(:created)
      end
    end

    context "as a viewer" do
      include_context "authenticated viewer"

      it "returns 403" do
        post "/api/v1/organizations/#{organization.id}/revenue_streams",
          params: valid_params.to_json,
          headers: headers

        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe "POST /api/v1/organizations/:id/revenue_streams/import" do
    let(:import_rows) do
      [
        { name: "Enterprise Annual", stream_type: "subscription", currency: "USD", billing_interval: "annual" },
        { name: "Usage API", stream_type: "usage_based", currency: "EUR", billing_interval: "monthly" }
      ]
    end

    context "as an analyst" do
      include_context "authenticated analyst"

      it "bulk creates streams and returns summary" do
        post "/api/v1/organizations/#{organization.id}/revenue_streams/import",
          params: { streams: import_rows }.to_json,
          headers: headers

        expect(response).to have_http_status(:ok)
        data = response.parsed_body["data"]
        expect(data["created"]).to eq(2)
      end

      it "returns 207 when some rows have errors" do
        mixed_rows = import_rows + [{ name: "Bad", stream_type: "bogus", currency: "USD" }]
        post "/api/v1/organizations/#{organization.id}/revenue_streams/import",
          params: { streams: mixed_rows }.to_json,
          headers: headers

        expect(response).to have_http_status(:multi_status)
        expect(response.parsed_body["errors"]).not_to be_empty
      end
    end
  end

  describe "DELETE /api/v1/organizations/:id/revenue_streams/:stream_id" do
    let!(:stream) { create(:revenue_stream, organization: organization, status: "active", is_primary: false) }

    it "archives the stream" do
      delete "/api/v1/organizations/#{organization.id}/revenue_streams/#{stream.id}",
        headers: headers

      expect(response).to have_http_status(:ok)
      expect(stream.reload.status).to eq("archived")
    end

    it "returns 404 for unknown stream" do
      delete "/api/v1/organizations/#{organization.id}/revenue_streams/99999",
        headers: headers

      expect(response).to have_http_status(:not_found)
    end
  end
end
