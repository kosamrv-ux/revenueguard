# frozen_string_literal: true

require "rails_helper"

RSpec.describe Organization, type: :model do
  describe "validations" do
    subject(:organization) { build(:organization) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_presence_of(:billing_email) }
    it { is_expected.to validate_uniqueness_of(:slug).case_insensitive }
    it { is_expected.to validate_inclusion_of(:plan).in_array(%w[starter growth enterprise]) }
    it { is_expected.to validate_inclusion_of(:status).in_array(%w[active suspended churned]) }

    it "validates slug format" do
      organization.slug = "invalid slug!"
      expect(organization).not_to be_valid
      expect(organization.errors[:slug]).to include("only lowercase letters, numbers, and hyphens")
    end

    it "accepts valid slugs" do
      organization.slug = "my-company-123"
      expect(organization).to be_valid
    end

    it "validates anomaly_threshold is positive" do
      organization.anomaly_threshold = -1.0
      expect(organization).not_to be_valid
    end

    it "validates anomaly_threshold does not exceed 10" do
      organization.anomaly_threshold = 10.5
      expect(organization).not_to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to have_many(:memberships).dependent(:destroy) }
    it { is_expected.to have_many(:users).through(:memberships) }
    it { is_expected.to have_many(:revenue_streams).dependent(:destroy) }
    it { is_expected.to have_many(:billing_records).dependent(:destroy) }
    it { is_expected.to have_many(:anomaly_detections).dependent(:destroy) }
    it { is_expected.to have_many(:alerts).dependent(:destroy) }
  end

  describe "#trial_active?" do
    it "returns true when trial_ends_at is in the future" do
      org = build(:organization, :on_trial)
      expect(org.trial_active?).to be(true)
    end

    it "returns false when trial_ends_at is in the past" do
      org = build(:organization, trial_ends_at: 1.day.ago)
      expect(org.trial_active?).to be(false)
    end

    it "returns false when trial_ends_at is nil" do
      org = build(:organization, trial_ends_at: nil)
      expect(org.trial_active?).to be(false)
    end
  end

  describe "#member?" do
    let(:org)  { create(:organization) }
    let(:user) { create(:user) }

    it "returns true when user has a membership" do
      create(:membership, organization: org, user: user)
      expect(org.member?(user)).to be(true)
    end

    it "returns false when user has no membership" do
      expect(org.member?(user)).to be(false)
    end
  end

  describe "#owner?" do
    let(:org)   { create(:organization) }
    let(:owner) { create(:user) }
    let(:viewer) { create(:user) }

    before do
      create(:membership, :owner, organization: org, user: owner)
      create(:membership, :viewer, organization: org, user: viewer)
    end

    it "returns true for owners" do
      expect(org.owner?(owner)).to be(true)
    end

    it "returns false for non-owners" do
      expect(org.owner?(viewer)).to be(false)
    end
  end

  describe "slug normalization" do
    it "generates slug from name when slug is blank" do
      org = create(:organization, name: "Acme Corp", slug: nil)
      expect(org.slug).to eq("acme-corp")
    end

    it "strips leading and trailing hyphens" do
      org = build(:organization, name: "  --Acme Corp--  ", slug: nil)
      org.valid?
      expect(org.slug).not_to start_with("-")
      expect(org.slug).not_to end_with("-")
    end
  end
end
