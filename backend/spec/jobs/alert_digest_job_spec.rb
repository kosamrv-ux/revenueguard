# frozen_string_literal: true

require "rails_helper"

RSpec.describe AlertDigestJob, type: :job do
  include ActiveJob::TestHelper

  let(:organization) { create(:organization) }
  let(:owner)        { create(:user) }
  let!(:membership)  { create(:membership, user: owner, organization: organization, role: "owner", accepted_at: Time.current) }

  describe "#perform" do
    context "with unresolved alerts in the last 24 hours" do
      let!(:critical_alert) do
        create(:alert, :critical, organization: organization,
          sent_at: 2.hours.ago, status: "sent")
      end

      let!(:high_alert) do
        create(:alert, organization: organization,
          severity: "high", sent_at: 4.hours.ago, status: "sent")
      end

      it "enqueues a digest email for the org owner" do
        expect(AlertMailer).to receive(:daily_digest).and_return(
          double("mail", deliver_later: true)
        )
        described_class.perform_now(organization.id)
      end
    end

    context "with no alerts in the last 24 hours" do
      it "does not send any emails" do
        expect(AlertMailer).not_to receive(:daily_digest)
        described_class.perform_now(organization.id)
      end
    end

    context "with only resolved alerts" do
      let!(:resolved_alert) do
        create(:alert, :resolved, organization: organization,
          sent_at: 5.hours.ago)
      end

      it "does not send a digest (resolved alerts are excluded)" do
        expect(AlertMailer).not_to receive(:daily_digest)
        described_class.perform_now(organization.id)
      end
    end

    context "when called without organization_id (all-orgs run)" do
      let!(:alert_for_org) do
        create(:alert, organization: organization, sent_at: 1.hour.ago, status: "sent")
      end

      it "processes all organizations" do
        expect(AlertMailer).to receive(:daily_digest).at_least(:once).and_return(
          double("mail", deliver_later: true)
        )
        described_class.perform_now
      end
    end
  end
end
