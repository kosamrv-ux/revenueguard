# frozen_string_literal: true

require "rails_helper"

RSpec.describe Integrations::StripeSyncService do
  let(:org) { create(:organization, stripe_customer_id: "cus_test123") }
  let(:service) { described_class.new(org) }

  describe "#sync_event" do
    context "with invoice.paid event" do
      let(:payload) do
        {
          "data" => {
            "object" => {
              "id"           => "in_test001",
              "customer"     => "cus_test123",
              "amount_paid"  => 149900,
              "currency"     => "usd",
              "period_start" => 1_746_057_600,  # 2026-05-01
              "period_end"   => 1_748_649_600,  # 2026-05-31
              "status"       => "paid"
            }
          }
        }
      end

      it "creates a BillingRecord" do
        expect {
          service.sync_event("invoice.paid", payload)
        }.to change { BillingRecord.unscoped.where(organization: org).count }.by(1)
      end

      it "sets correct amount_cents" do
        service.sync_event("invoice.paid", payload)
        record = BillingRecord.unscoped.find_by(external_id: "in_test001")
        expect(record.amount_cents).to eq(149_900)
      end

      it "upcases currency" do
        service.sync_event("invoice.paid", payload)
        record = BillingRecord.unscoped.find_by(external_id: "in_test001")
        expect(record.currency).to eq("USD")
      end

      it "returns result with created: 1" do
        result = service.sync_event("invoice.paid", payload)
        expect(result.created).to eq(1)
        expect(result.updated).to eq(0)
      end
    end

    context "with duplicate invoice (upsert)" do
      let(:existing) { create(:billing_record, organization: org, source: "stripe", external_id: "in_dup001", amount_cents: 100) }

      let(:payload) do
        {
          "data" => {
            "object" => {
              "id"          => existing.external_id,
              "customer"    => org.stripe_customer_id,
              "amount_paid" => 20_000,
              "currency"    => "usd",
              "period_start" => Time.current.to_i,
              "period_end"   => Time.current.to_i
            }
          }
        }
      end

      it "updates the existing record" do
        service.sync_event("invoice.paid", payload)
        expect(existing.reload.amount_cents).to eq(20_000)
      end

      it "returns result with updated: 1" do
        result = service.sync_event("invoice.paid", payload)
        expect(result.updated).to eq(1)
        expect(result.created).to eq(0)
      end
    end

    context "with charge.refunded event" do
      let(:payload) do
        {
          "data" => {
            "object" => {
              "id"       => "ch_refund01",
              "customer" => org.stripe_customer_id,
              "invoice"  => nil,
              "amount"   => 5_000,
              "currency" => "usd",
              "created"  => Time.current.to_i,
              "refunds"  => {
                "data" => [
                  {
                    "id"       => "re_001",
                    "amount"   => 5_000,
                    "currency" => "usd",
                    "created"  => Time.current.to_i,
                    "reason"   => "duplicate"
                  }
                ]
              }
            }
          }
        }
      end

      it "creates a BillingRecord with negative amount_cents" do
        service.sync_event("charge.refunded", payload)
        record = BillingRecord.unscoped.find_by(external_id: "refund_re_001")
        expect(record.amount_cents).to be_negative
        expect(record.amount_cents).to eq(-5_000)
      end
    end

    context "with invoice.payment_failed event" do
      let(:payload) do
        {
          "data" => {
            "object" => {
              "id"          => "in_failed01",
              "customer"    => org.stripe_customer_id,
              "amount_due"  => 9_900,
              "currency"    => "usd",
              "period_start" => Time.current.to_i,
              "period_end"   => Time.current.to_i
            }
          }
        }
      end

      it "creates a flagged BillingRecord" do
        service.sync_event("invoice.payment_failed", payload)
        record = BillingRecord.unscoped.find_by(external_id: "in_failed01")
        expect(record.flagged).to be true
      end
    end
  end
end
