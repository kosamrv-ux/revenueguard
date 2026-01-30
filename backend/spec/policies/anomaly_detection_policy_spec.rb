# frozen_string_literal: true

require "rails_helper"

RSpec.describe AnomalyDetectionPolicy, type: :policy do
  let(:organization) { create(:organization) }
  let(:anomaly)      { build_stubbed(:anomaly_detection, organization: organization) }

  before { Current.organization = organization }
  after  { Current.organization = nil }

  subject { described_class }

  context "as an owner" do
    let(:user) { create(:user) }
    before { create(:membership, user: user, organization: organization, role: "owner") }

    permissions :index?, :show?, :acknowledge?, :mark_false_positive?, :destroy?, :bulk_dismiss? do
      it { is_expected.to permit(user, anomaly) }
    end
  end

  context "as an analyst" do
    let(:user) { create(:user) }
    before { create(:membership, user: user, organization: organization, role: "analyst") }

    permissions :index?, :show?, :acknowledge?, :mark_false_positive? do
      it { is_expected.to permit(user, anomaly) }
    end

    permissions :destroy?, :bulk_dismiss? do
      it { is_expected.not_to permit(user, anomaly) }
    end
  end

  context "as a viewer" do
    let(:user) { create(:user) }
    before { create(:membership, user: user, organization: organization, role: "viewer") }

    permissions :index?, :show? do
      it { is_expected.to permit(user, anomaly) }
    end

    permissions :acknowledge?, :mark_false_positive?, :destroy?, :bulk_dismiss? do
      it { is_expected.not_to permit(user, anomaly) }
    end
  end

  context "as a non-member" do
    let(:user) { create(:user) }

    permissions :index?, :show?, :acknowledge?, :mark_false_positive?, :destroy? do
      it { is_expected.not_to permit(user, anomaly) }
    end
  end
end
