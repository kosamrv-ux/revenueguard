# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Reconciliation endpoints", type: :request do
  include_context "authenticated org"

  describe "POST /api/v1/organizations/:id/reconciliations" do
    let(:valid_params) do
      {
        period_start: 30.days.ago.to_date.iso8601,
        period_end:   1.day.ago.to_date.iso8601
      }
    end

    context "as an owner" do
      it "creates an audit report and returns 202" do
        expect(ReconcileBillingJob).to receive(:perform_later)

        expect {
          post "/api/v1/organizations/#{organization.id}/reconciliations",
            params: valid_params.to_json,
            headers: headers
        }.to change(AuditReport, :count).by(1)

        expect(response).to have_http_status(:accepted)
      end

      it "returns the audit report ID for polling" do
        allow(ReconcileBillingJob).to receive(:perform_later)
        post "/api/v1/organizations/#{organization.id}/reconciliations",
          params: valid_params.to_json,
          headers: headers

        expect(response.parsed_body.dig("data", "id")).to be_present
        expect(response.parsed_body.dig("data", "status")).to eq("pending")
      end

      it "rejects periods exceeding 366 days" do
        params = { period_start: 400.days.ago.to_date.iso8601, period_end: Date.today.iso8601 }
        post "/api/v1/organizations/#{organization.id}/reconciliations",
          params: params.to_json,
          headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body.dig("error", "code")).to eq("INVALID_PERIOD")
      end
    end

    context "as a viewer" do
      include_context "authenticated viewer"

      it "returns 403" do
        post "/api/v1/organizations/#{organization.id}/reconciliations",
          params: valid_params.to_json,
          headers: headers

        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe "GET /api/v1/organizations/:id/reconciliations/:report_id" do
    let!(:report) do
      create(:audit_report,
        organization: organization,
        report_type: "billing_reconciliation",
        status: "completed",
        summary: { "total_checked" => 100, "discrepancy_count" => 3 })
    end

    it "returns the reconciliation report" do
      get "/api/v1/organizations/#{organization.id}/reconciliations/#{report.id}",
        headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "status")).to eq("completed")
      expect(response.parsed_body.dig("data", "summary", "discrepancy_count")).to eq(3)
    end

    it "returns 404 for unknown report" do
      get "/api/v1/organizations/#{organization.id}/reconciliations/99999",
        headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
