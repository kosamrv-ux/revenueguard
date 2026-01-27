# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Churn Risk endpoints", type: :request do
  include_context "authenticated org"

  let(:stream) { create(:revenue_stream, organization: organization) }

  before do
    # Create some billing records to have meaningful data
    create_list(:billing_record, 5,
      organization: organization,
      revenue_stream: stream,
      status: "paid",
      billed_at: 30.days.ago)
  end

  describe "GET /api/v1/organizations/:id/churn_risk" do
    it "returns 200 with churn risk data" do
      get "/api/v1/organizations/#{organization.id}/churn_risk",
        headers: headers

      expect(response).to have_http_status(:ok)
      json = response.parsed_body
      expect(json["data"]).to include(
        "organization_id" => organization.id,
        "risk_score" => be_a(Float),
        "risk_tier" => be_in(%w[healthy at_risk critical])
      )
    end

    it "includes signals in the response" do
      get "/api/v1/organizations/#{organization.id}/churn_risk",
        headers: headers

      expect(response.parsed_body.dig("data", "signals")).to be_a(Hash)
    end

    it "returns 401 without authentication" do
      get "/api/v1/organizations/#{organization.id}/churn_risk"
      expect(response).to have_http_status(:unauthorized)
    end

    it "returns 403 for a non-member" do
      stranger = create(:user)
      get "/api/v1/organizations/#{organization.id}/churn_risk",
        headers: auth_headers_for(stranger)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "GET /api/v1/organizations/:id/churn_risk/streams" do
    before { create(:revenue_stream, organization: organization) }

    it "returns churn risks for all streams" do
      get "/api/v1/organizations/#{organization.id}/churn_risk/streams",
        headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to be_an(Array)
    end

    it "includes meta with high_risk_count" do
      get "/api/v1/organizations/#{organization.id}/churn_risk/streams",
        headers: headers

      meta = response.parsed_body["meta"]
      expect(meta).to have_key("high_risk_count")
    end
  end
end
