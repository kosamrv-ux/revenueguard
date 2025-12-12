# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Anomalies", type: :request do
  let(:org)     { create(:organization, anomaly_threshold: 2.5) }
  let(:user)    { create(:user) }
  let(:stream)  { create(:revenue_stream, organization: org, is_primary: true) }

  before do
    create(:membership, :owner, organization: org, user: user)
    @headers = auth_headers_for(user)
  end

  describe "GET /api/v1/organizations/:org_id/anomalies" do
    let!(:critical_anomaly) do
      create(:anomaly_detection, organization: org, revenue_stream: stream,
        severity: "critical", acknowledged: false, detected_at: 1.hour.ago)
    end
    let!(:acknowledged_anomaly) do
      create(:anomaly_detection, organization: org, revenue_stream: stream,
        severity: "high", acknowledged: true, acknowledged_by_id: user.id,
        acknowledged_at: 30.minutes.ago, detected_at: 2.hours.ago)
    end
    let!(:false_positive) do
      create(:anomaly_detection, organization: org, revenue_stream: stream,
        severity: "medium", false_positive: true, detected_at: 3.hours.ago)
    end

    it "returns 200 with anomaly list" do
      get "/api/v1/organizations/#{org.id}/anomalies", headers: @headers
      expect(response).to have_http_status(:ok)
    end

    it "excludes false positives by default" do
      get "/api/v1/organizations/#{org.id}/anomalies", headers: @headers
      ids = json_response["data"].map { |a| a["id"] }
      expect(ids).not_to include(false_positive.id)
    end

    it "includes unacknowledged count in meta" do
      get "/api/v1/organizations/#{org.id}/anomalies", headers: @headers
      expect(json_response["meta"]).to have_key("unacknowledged_count")
    end

    it "filters by severity" do
      get "/api/v1/organizations/#{org.id}/anomalies",
        params: { severity: "critical" },
        headers: @headers

      severities = json_response["data"].map { |a| a["attributes"]["severity"] }.uniq
      expect(severities).to eq(["critical"])
    end

    it "filters to unacknowledged only" do
      get "/api/v1/organizations/#{org.id}/anomalies",
        params: { unacknowledged: "true" },
        headers: @headers

      acknowledged_values = json_response["data"].map { |a| a["attributes"]["acknowledged"] }
      expect(acknowledged_values).to all(be(false))
    end
  end

  describe "PATCH /api/v1/organizations/:org_id/anomalies/:id/acknowledge" do
    let!(:anomaly) do
      create(:anomaly_detection, organization: org, revenue_stream: stream,
        severity: "high", acknowledged: false, detected_at: 1.hour.ago)
    end

    it "acknowledges the anomaly" do
      patch "/api/v1/organizations/#{org.id}/anomalies/#{anomaly.id}/acknowledge",
        params: { notes: "Investigated and resolved" }.to_json,
        headers: @headers.merge("Content-Type" => "application/json")

      expect(response).to have_http_status(:ok)
      expect(anomaly.reload.acknowledged).to be(true)
      expect(anomaly.reload.notes).to eq("Investigated and resolved")
    end

    it "returns 409 when already acknowledged" do
      anomaly.acknowledge!(user: user)

      patch "/api/v1/organizations/#{org.id}/anomalies/#{anomaly.id}/acknowledge",
        headers: @headers

      expect(response).to have_http_status(:conflict)
      expect(json_errors["code"]).to eq("CONFLICT")
    end
  end

  describe "PATCH /api/v1/organizations/:org_id/anomalies/:id/mark_false_positive" do
    let!(:anomaly) do
      create(:anomaly_detection, organization: org, severity: "medium",
        acknowledged: false, detected_at: 1.hour.ago)
    end

    it "marks the anomaly as a false positive" do
      patch "/api/v1/organizations/#{org.id}/anomalies/#{anomaly.id}/mark_false_positive",
        params: { notes: "Expected seasonal variation" }.to_json,
        headers: @headers.merge("Content-Type" => "application/json")

      expect(response).to have_http_status(:ok)
      expect(anomaly.reload.false_positive).to be(true)
      expect(anomaly.reload.acknowledged).to be(true)
    end
  end
end
