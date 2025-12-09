# frozen_string_literal: true

# Computes MRR metrics from billing records in PostgreSQL.
# Used as a fallback when ClickHouse is unavailable, and for small organizations
# where the overhead of the ClickHouse query path is not worth it.
#
# For large organizations (> 100k records), the ClickHouse path via
# ClickhouseDashboardService is always preferred.
class MrrCalculator
  Result = Struct.new(
    :current_mrr_cents,
    :previous_mrr_cents,
    :mrr_change_pct,
    :new_mrr_cents,
    :expansion_mrr_cents,
    :contraction_mrr_cents,
    :churned_mrr_cents,
    :net_mrr_cents,
    :active_subscriptions,
    :churn_rate,
    keyword_init: true
  )

  def initialize(organization, revenue_stream: nil)
    @org    = organization
    @stream = revenue_stream
  end

  def calculate(from:, to:)
    current_period = { from: from, to: to }
    previous_period = { from: from - (to - from), to: from }

    current_mrr  = revenue_in_period(current_period)
    previous_mrr = revenue_in_period(previous_period)
    mrr_change   = previous_mrr.zero? ? 0.0 : ((current_mrr - previous_mrr).to_f / previous_mrr * 100).round(2)

    current_new     = new_revenue_in_period(current_period)
    current_churned = churned_revenue_estimate(current_period)

    active_subs = base_scope
      .revenue_events
      .in_period(from, to)
      .select(:subscription_id)
      .distinct
      .count

    # Simplified churn rate — net cancellations / beginning subscriptions
    beginning_subs = base_scope
      .revenue_events
      .in_period(previous_period[:from], previous_period[:to])
      .select(:subscription_id)
      .distinct
      .count

    churn_events = base_scope
      .churn_events
      .in_period(from, to)
      .count

    churn_rate = beginning_subs.zero? ? 0.0 : (churn_events.to_f / beginning_subs * 100).round(2)

    Result.new(
      current_mrr_cents: current_mrr,
      previous_mrr_cents: previous_mrr,
      mrr_change_pct: mrr_change,
      new_mrr_cents: current_new,
      expansion_mrr_cents: 0,    # TODO: requires plan history
      contraction_mrr_cents: 0,  # TODO: requires plan history
      churned_mrr_cents: current_churned,
      net_mrr_cents: current_mrr - previous_mrr,
      active_subscriptions: active_subs,
      churn_rate: churn_rate
    )
  end

  private

  def base_scope
    scope = @org.billing_records
    scope = scope.where(revenue_stream: @stream) if @stream
    scope
  end

  def revenue_in_period(period)
    base_scope.revenue_events.in_period(period[:from], period[:to]).sum(:amount_cents)
  end

  def new_revenue_in_period(period)
    base_scope
      .where(event_type: "customer.subscription.created")
      .in_period(period[:from], period[:to])
      .sum(:amount_cents)
  end

  def churned_revenue_estimate(period)
    # Approximate churned MRR as average subscription value × number of churns
    avg_sub_value = base_scope.revenue_events.in_period(period[:from], period[:to]).average(:amount_cents)&.to_f || 0
    churn_count   = base_scope.churn_events.in_period(period[:from], period[:to]).count
    -(avg_sub_value * churn_count).round
  end
end
