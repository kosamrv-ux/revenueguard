# frozen_string_literal: true

require "rails_helper"

RSpec.describe BillingEventNormalizer, type: :service do
  let(:stripe_invoice_paid_payload) do
    {
      "id" => "evt_1OXbKR2eZvKYlo2C6Uk2Zp4j",
      "type" => "invoice.paid",
      "created" => 1_730_000_000,
      "data" => {
        "object" => {
          "id" => "in_1OXbKR2eZvKYlo2CABCdef",
          "customer" => "cus_Oa1h9s2lkVMvEk",
          "subscription" => "sub_1OXbKR2eZvKYlo2CABC123",
          "amount_paid" => 4999,
          "currency" => "usd",
          "period" => {
            "start" => 1_727_000_000,
            "end" => 1_729_600_000
          },
          "plan" => {
            "id" => "price_growth_monthly",
            "product" => "prod_growth"
          },
          "metadata" => { "internal_ref" => "ref_001" }
        }
      }
    }
  end

  let(:chargebee_subscription_renewed_payload) do
    {
      "id" => "cbevent_abc123",
      "event_type" => "subscription_renewed",
      "occurred_at" => 1_730_000_000,
      "content" => {
        "invoice" => {
          "id" => "inv_cbevent_abc123",
          "customer_id" => "cbcust_xyz789",
          "subscription_id" => "cbsub_xyz789",
          "amount_paid" => 49.99,
          "currency_code" => "USD",
          "billing_period_start" => 1_727_000_000,
          "billing_period_end" => 1_729_600_000,
          "meta_data" => {}
        },
        "subscription" => {
          "id" => "cbsub_xyz789",
          "plan_id" => "growth-monthly",
          "current_term_start" => 1_727_000_000,
          "current_term_end" => 1_729_600_000
        }
      }
    }
  end

  describe ".normalize" do
    context "with Stripe invoice.paid event" do
      subject(:result) { described_class.normalize(provider: "stripe", payload: stripe_invoice_paid_payload) }

      it "returns a BillingEventPayload" do
        expect(result).to be_a(BillingEventNormalizer::BillingEventPayload)
      end

      it "extracts the external event ID" do
        expect(result.external_event_id).to eq("evt_1OXbKR2eZvKYlo2C6Uk2Zp4j")
      end

      it "sets the provider to stripe" do
        expect(result.provider).to eq("stripe")
      end

      it "extracts the event type" do
        expect(result.event_type).to eq("invoice.paid")
      end

      it "extracts the amount in cents" do
        expect(result.amount_cents).to eq(4999)
      end

      it "upcases the currency" do
        expect(result.currency).to eq("USD")
      end

      it "extracts the customer ID" do
        expect(result.customer_id).to eq("cus_Oa1h9s2lkVMvEk")
      end

      it "extracts the subscription ID" do
        expect(result.subscription_id).to eq("sub_1OXbKR2eZvKYlo2CABC123")
      end

      it "extracts the plan ID" do
        expect(result.plan_id).to eq("price_growth_monthly")
      end

      it "extracts the product ID" do
        expect(result.product_id).to eq("prod_growth")
      end

      it "parses event_occurred_at from the created timestamp" do
        expect(result.event_occurred_at).to eq(Time.at(1_730_000_000).utc)
      end

      it "extracts metadata" do
        expect(result.metadata).to eq("internal_ref" => "ref_001")
      end
    end

    context "with Chargebee subscription_renewed event" do
      subject(:result) do
        described_class.normalize(provider: "chargebee", payload: chargebee_subscription_renewed_payload)
      end

      it "maps subscription_renewed to invoice.paid event type" do
        expect(result.event_type).to eq("invoice.paid")
      end

      it "converts dollar amount to cents" do
        expect(result.amount_cents).to eq(4999)
      end

      it "extracts customer ID" do
        expect(result.customer_id).to eq("cbcust_xyz789")
      end

      it "extracts plan ID from subscription" do
        expect(result.plan_id).to eq("growth-monthly")
      end
    end

    context "with unsupported provider" do
      it "raises UnsupportedProviderError" do
        expect {
          described_class.normalize(provider: "recurly", payload: {})
        }.to raise_error(BillingEventNormalizer::UnsupportedProviderError, /Unknown provider: recurly/)
      end
    end

    context "with malformed Stripe payload" do
      it "raises NormalizationError when required fields are missing" do
        expect {
          described_class.normalize(provider: "stripe", payload: { "type" => "invoice.paid" })
        }.to raise_error(BillingEventNormalizer::NormalizationError)
      end
    end
  end
end
