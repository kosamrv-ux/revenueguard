# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Dashboards::Cohort", type: :request do
  let(:org)  { create(:organization) }
  let(:user) { create(:user) }

  before do
    create(:membership, :owner, organization: org, user: user)
    @headers = auth_headers_for(user)
  end

  describe "GET /api/v1/organizations/:org_id/dashboards/cohort" do
    context "with no billing data" do
      it "returns 200 with an empty cohort array" do
        get "/api/v1/organizations/#{org.id}/dashboards/cohort",
          params: { periods: "3" },
          headers: @headers

        expect(response).to have_http_status(:ok)
        expect(json_response["data"]).to eq([])
        expect(json_response["meta"]["periods"]).to eq(3)
      end
    end

    context "with billing records" do
      before do
        stream = create(:revenue_stream, :primary, organization: org)
        # Cohort 1: 5 customers, all renewed in months 1 and 2
        5.times do |i|
          customer_id = "cus_cohort1_#{i}"
          create(:billing_record, :stripe, :invoice_paid, organization: org,
            revenue_stream: stream, customer_id: customer_id,
            occurred_at: 3.months.ago, external_event_id: "evt_c1_m0_#{i}")
          create(:billing_record, :stripe, :invoice_paid, organization: org,
            revenue_stream: stream, customer_id: customer_id,
            occurred_at: 2.months.ago, external_event_id: "evt_c1_m1_#{i}")
          create(:billing_record, :stripe, :invoice_paid, organization: org,
            revenue_stream: stream, customer_id: customer_id,
            occurred_at: 1.month.ago, external_event_id: "evt_c1_m2_#{i}")
        end

        # Cohort 2: 4 customers, only 2 renewed in month 1
        4.times do |i|
          customer_id = "cus_cohort2_#{i}"
          create(:billing_record, :stripe, :invoice_paid, organization: org,
            revenue_stream: stream, customer_id: customer_id,
            occurred_at: 2.months.ago, external_event_id: "evt_c2_m0_#{i}")
          next if i >= 2

          create(:billing_record, :stripe, :invoice_paid, organization: org,
            revenue_stream: stream, customer_id: customer_id,
            occurred_at: 1.month.ago, external_event_id: "evt_c2_m1_#{i}")
        end
      end

      it "includes cohort rows with retention arrays" do
        get "/api/v1/organizations/#{org.id}/dashboards/cohort",
          params: { periods: "3" },
          headers: @headers

        expect(response).to have_http_status(:ok)
        rows = json_response["data"]
        expect(rows).not_to be_empty

        row = rows.find { |r| r["cohort_size"] == 5 }
        expect(row).not_to be_nil
        expect(row["retention"][0]).to eq(100.0)
      end

      it "first retention cell is always 100.0" do
        get "/api/v1/organizations/#{org.id}/dashboards/cohort",
          params: { periods: "3" },
          headers: @headers

        json_response["data"].each do |row|
          expect(row["retention"].first).to eq(100.0)
        end
      end

      it "meta includes periods matching the query param" do
        get "/api/v1/organizations/#{org.id}/dashboards/cohort",
          params: { periods: "6" },
          headers: @headers

        expect(json_response["meta"]["periods"]).to eq(6)
      end

      it "defaults to 3 periods when param is missing" do
        get "/api/v1/organizations/#{org.id}/dashboards/cohort",
          headers: @headers

        expect(json_response["meta"]["periods"]).to eq(3)
      end

      it "ignores invalid periods param and falls back to default" do
        get "/api/v1/organizations/#{org.id}/dashboards/cohort",
          params: { periods: "99" },
          headers: @headers

        expect(json_response["meta"]["periods"]).to eq(3)
      end
    end

    it "returns 401 without authentication" do
      get "/api/v1/organizations/#{org.id}/dashboards/cohort"
      expect(response).to have_http_status(:unauthorized)
    end

    it "returns 403 for a user from a different organization" do
      other_user = create(:user)
      other_headers = auth_headers_for(other_user)

      get "/api/v1/organizations/#{org.id}/dashboards/cohort",
        headers: other_headers

      expect(response).to have_http_status(:forbidden)
    end
  end
end
