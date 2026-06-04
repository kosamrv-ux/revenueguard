# frozen_string_literal: true

require "rails_helper"

RSpec.describe "GET /api/v2/organizations/:org_id/anomalies", type: :request do
  let(:org)  { create(:organization, plan: "growth") }
  let(:user) { create(:user, :owner, organization: org) }
  let(:headers) { auth_headers(user) }

  let!(:stream)  { create(:revenue_stream, organization: org) }
  let!(:high)    { create(:anomaly_detection, :high, organization: org, revenue_stream: stream, detected_at: 2.days.ago) }
  let!(:critical) { create(:anomaly_detection, :critical, organization: org, revenue_stream: stream, detected_at: 1.day.ago) }
  let!(:low_fp)  { create(:anomaly_detection, :low, organization: org, revenue_stream: stream, false_positive: true) }
  let!(:other_org_anomaly) { create(:anomaly_detection) }  # different org — must not appear

  describe "response envelope" do
    before { get "/api/v2/organizations/#{org.id}/anomalies", headers: }

    it "returns 200" do
      expect(response).to have_http_status(:ok)
    end

    it "wraps data in v2 envelope" do
      body = JSON.parse(response.body)
      expect(body).to have_key("data")
      expect(body).to have_key("meta")
      expect(body).to have_key("links")
    end

    it "includes api_version in meta" do
      meta = JSON.parse(response.body)["meta"]
      expect(meta["api_version"]).to eq("2")
    end

    it "returns X-API-Version header" do
      expect(response.headers["X-API-Version"]).to eq("2")
    end
  end

  describe "tenant isolation" do
    it "does not return anomalies from other organizations" do
      get "/api/v2/organizations/#{org.id}/anomalies", headers:
      ids = JSON.parse(response.body)["data"].map { |a| a["id"] }
      expect(ids).not_to include(other_org_anomaly.id)
    end
  end

  describe "severity filter" do
    it "returns only high severity anomalies" do
      get "/api/v2/organizations/#{org.id}/anomalies", params: { severity: "high" }, headers:
      data = JSON.parse(response.body)["data"]
      expect(data.map { |a| a["severity"] }.uniq).to eq(["high"])
    end
  end

  describe "anomaly shape" do
    before { get "/api/v2/organizations/#{org.id}/anomalies", headers: }

    it "embeds revenue_stream object" do
      anomaly = JSON.parse(response.body)["data"].find { |a| a["id"] == high.id }
      expect(anomaly["revenue_stream"]).to include(
        "id"   => stream.id,
        "name" => stream.name
      )
    end

    it "includes severity_score" do
      anomaly = JSON.parse(response.body)["data"].find { |a| a["id"] == high.id }
      expect(anomaly).to have_key("severity_score")
    end

    it "includes detector_version" do
      anomaly = JSON.parse(response.body)["data"].find { |a| a["id"] == high.id }
      expect(anomaly).to have_key("detector_version")
    end
  end

  describe "pagination" do
    before do
      create_list(:anomaly_detection, 26, organization: org, revenue_stream: stream)
    end

    it "returns has_more: true when results exceed per_page" do
      get "/api/v2/organizations/#{org.id}/anomalies", headers:
      meta = JSON.parse(response.body)["meta"]
      expect(meta["has_more"]).to be true
      expect(meta["next_cursor"]).to be_present
    end

    it "returns the next page when cursor is provided" do
      get "/api/v2/organizations/#{org.id}/anomalies", headers:
      cursor = JSON.parse(response.body)["meta"]["next_cursor"]

      get "/api/v2/organizations/#{org.id}/anomalies", params: { cursor: }, headers:
      expect(response).to have_http_status(:ok)
    end
  end

  describe "empty state" do
    let!(:org_empty) { create(:organization) }
    let!(:user_empty) { create(:user, :owner, organization: org_empty) }

    it "returns empty data array for org with no anomalies" do
      get "/api/v2/organizations/#{org_empty.id}/anomalies", headers: auth_headers(user_empty)
      data = JSON.parse(response.body)["data"]
      expect(data).to eq([])
    end
  end

  describe "authentication" do
    it "returns 401 without token" do
      get "/api/v2/organizations/#{org.id}/anomalies"
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
