# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::BillingRecords", type: :request do
  let(:org)  { create(:organization) }
  let(:user) { create(:user) }
  let(:stream) { create(:revenue_stream, organization: org, provider: "stripe", is_primary: true) }

  before do
    create(:membership, :owner, organization: org, user: user)
    @headers = auth_headers_for(user)
  end

  describe "GET /api/v1/organizations/:organization_id/billing_records" do
    context "with valid membership" do
      before do
        create_list(:billing_record, 3, :invoice_paid, organization: org, revenue_stream: stream)
        create(:billing_record, :payment_failed, organization: org, revenue_stream: stream)
      end

      it "returns 200 with billing records" do
        get "/api/v1/organizations/#{org.id}/billing_records", headers: @headers
        expect(response).to have_http_status(:ok)
      end

      it "returns all records with pagination metadata" do
        get "/api/v1/organizations/#{org.id}/billing_records", headers: @headers
        data = json_response

        expect(data["data"].length).to eq(4)
        expect(data["meta"]).to include("total", "page", "per_page", "pages")
        expect(data["meta"]["total"]).to eq(4)
      end

      it "filters by event_type" do
        get "/api/v1/organizations/#{org.id}/billing_records",
          params: { event_type: "invoice.paid" },
          headers: @headers

        expect(json_response["data"].length).to eq(3)
        expect(json_response["data"]).to all(satisfy { |r| r["attributes"]["event_type"] == "invoice.paid" })
      end

      it "filters by provider" do
        create(:billing_record, :chargebee, organization: org, revenue_stream: stream)

        get "/api/v1/organizations/#{org.id}/billing_records",
          params: { provider: "stripe" },
          headers: @headers

        providers = json_response["data"].map { |r| r["attributes"]["provider"] }.uniq
        expect(providers).to eq(["stripe"])
      end

      it "paginates results" do
        create_list(:billing_record, 30, :invoice_paid, organization: org, revenue_stream: stream)

        get "/api/v1/organizations/#{org.id}/billing_records",
          params: { per_page: 10, page: 2 },
          headers: @headers

        expect(json_response["data"].length).to eq(10)
        expect(json_response["meta"]["page"]).to eq(2)
      end
    end

    context "without authentication" do
      it "returns 401" do
        get "/api/v1/organizations/#{org.id}/billing_records"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "for a different organization" do
      let(:other_org) { create(:organization) }

      it "returns 403 when user is not a member" do
        get "/api/v1/organizations/#{other_org.id}/billing_records", headers: @headers
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe "GET /api/v1/organizations/:organization_id/billing_records/:id" do
    let(:record) { create(:billing_record, :invoice_paid, organization: org, revenue_stream: stream) }

    it "returns the billing record" do
      get "/api/v1/organizations/#{org.id}/billing_records/#{record.id}", headers: @headers

      expect(response).to have_http_status(:ok)
      expect(json_data["id"]).to eq(record.id)
      expect(json_data["attributes"]["event_type"]).to eq("invoice.paid")
      expect(json_data["attributes"]["amount_dollars"]).to be_present
    end

    it "returns 404 for a record belonging to another org" do
      other_org    = create(:organization)
      other_record = create(:billing_record, organization: other_org)

      get "/api/v1/organizations/#{org.id}/billing_records/#{other_record.id}", headers: @headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST /api/v1/organizations/:organization_id/billing_records/audit" do
    it "creates an audit report and returns 202" do
      expect {
        post "/api/v1/organizations/#{org.id}/billing_records/audit",
          params: {
            audit: {
              report_type: "billing_accuracy",
              period_start: 30.days.ago.to_date.to_s,
              period_end: Date.yesterday.to_s
            }
          }.to_json,
          headers: @headers.merge("Content-Type" => "application/json")
      }.to have_enqueued_job(GenerateAuditReportJob)

      expect(response).to have_http_status(:accepted)
      expect(json_response["data"]["status"]).to eq("pending")
    end

    it "returns 422 when period_start is in the future" do
      post "/api/v1/organizations/#{org.id}/billing_records/audit",
        params: {
          audit: {
            report_type: "billing_accuracy",
            period_start: 5.days.from_now.to_date.to_s,
            period_end: 10.days.from_now.to_date.to_s
          }
        }.to_json,
        headers: @headers.merge("Content-Type" => "application/json")

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_errors["code"]).to eq("VALIDATION_ERROR")
    end
  end
end
