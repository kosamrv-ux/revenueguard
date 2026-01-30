# frozen_string_literal: true

require "rails_helper"

RSpec.describe RevenueForecaster, type: :service do
  let(:organization) { create(:organization) }

  def create_monthly_billing(months:, amount:)
    months.times do |i|
      create(:billing_record,
        organization: organization,
        revenue_stream: create(:revenue_stream, organization: organization),
        status: "paid",
        billed_at: (months - i).months.ago.beginning_of_month + 5.days,
        amount: amount + rand(-100..100))
    end
  end

  describe "#call" do
    context "with fewer than 3 months of history" do
      before { create_monthly_billing(months: 2, amount: 10_000) }

      subject(:result) { described_class.new(organization: organization).call }

      it "returns empty forecast" do
        expect(result.forecast).to be_empty
      end

      it "reports history months used" do
        expect(result.history_months_used).to be < 3
      end
    end

    context "with 6 months of history" do
      before { create_monthly_billing(months: 6, amount: 20_000) }

      subject(:result) { described_class.new(organization: organization, horizon_months: 3).call }

      it "returns 3 forecast points" do
        expect(result.forecast.size).to eq(3)
      end

      it "each point has required keys" do
        result.forecast.each do |point|
          expect(point.month).to be_present
          expect(point.forecasted_mrr).to be_a(Numeric)
          expect(point.lower_bound).to be_a(Numeric)
          expect(point.upper_bound).to be_a(Numeric)
        end
      end

      it "upper_bound >= forecasted_mrr >= lower_bound" do
        result.forecast.each do |point|
          expect(point.upper_bound).to be >= point.forecasted_mrr
          expect(point.forecasted_mrr).to be >= point.lower_bound
        end
      end

      it "all bounds are non-negative" do
        result.forecast.each do |point|
          expect(point.lower_bound).to be >= 0
          expect(point.upper_bound).to be >= 0
        end
      end

      it "includes model params in result" do
        expect(result.model_params).to include(:alpha, :beta, :final_level, :final_trend)
      end
    end

    context "with horizon_months capped at 6" do
      before { create_monthly_billing(months: 6, amount: 15_000) }

      it "returns at most 6 points even when requesting more" do
        result = described_class.new(organization: organization, horizon_months: 10).call
        expect(result.forecast.size).to be <= 6
      end
    end

    context "forecast months are in the future" do
      before { create_monthly_billing(months: 6, amount: 10_000) }

      it "all forecast months are in the future" do
        result = described_class.new(organization: organization, horizon_months: 3).call
        result.forecast.each do |point|
          expect(Date.parse(point.month)).to be >= Date.current.beginning_of_month
        end
      end
    end

    context "with growing revenue trend" do
      before do
        # Simulate month-over-month growth
        6.times do |i|
          create(:billing_record,
            organization: organization,
            revenue_stream: create(:revenue_stream, organization: organization),
            status: "paid",
            billed_at: (6 - i).months.ago.beginning_of_month + 1.day,
            amount: 10_000 + (i * 1_000))
        end
      end

      it "final trend is positive" do
        result = described_class.new(organization: organization, horizon_months: 3).call
        expect(result.model_params[:final_trend]).to be > 0
      end
    end
  end
end
