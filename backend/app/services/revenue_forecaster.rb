# frozen_string_literal: true

# RevenueForecastter generates a short-term MRR forecast using exponential
# smoothing (Holt's double exponential method) over historical monthly MRR.
#
# Why Holt's method?
#   - Handles both level and trend components without requiring a full ML model.
#   - Deterministic and auditable — important for B2B billing intelligence.
#   - Fast enough to run inline during dashboard requests for short horizons.
#
# For longer forecasts (>6 months) the Python ML service is preferred; this
# Ruby implementation covers the immediate dashboard "next 3 months" widget.
#
# Parameters:
#   alpha (0–1): smoothing factor for level (higher = more weight on recent data)
#   beta  (0–1): smoothing factor for trend
class RevenueForecaster
  DEFAULT_ALPHA     = 0.3
  DEFAULT_BETA      = 0.1
  MIN_HISTORY_MONTHS = 3

  ForecastPoint = Struct.new(:month, :forecasted_mrr, :lower_bound, :upper_bound, keyword_init: true)

  Result = Struct.new(:forecast, :model_params, :history_months_used, keyword_init: true)

  def initialize(organization:, horizon_months: 3, alpha: DEFAULT_ALPHA, beta: DEFAULT_BETA)
    @organization   = organization
    @horizon_months = horizon_months
    @alpha          = alpha
    @beta           = beta
  end

  def call
    history = fetch_monthly_mrr_history

    if history.size < MIN_HISTORY_MONTHS
      return Result.new(forecast: [], model_params: {}, history_months_used: history.size)
    end

    values = history.map { |h| h[:mrr].to_f }
    level, trend = initialize_components(values)

    # Smooth over history
    values[1..].each do |v|
      prev_level = level
      level = @alpha * v + (1 - @alpha) * (level + trend)
      trend = @beta * (level - prev_level) + (1 - @beta) * trend
    end

    # Residuals for confidence interval
    stddev = residual_stddev(values, level, trend)

    forecast = (1..@horizon_months).map do |h|
      forecasted = level + h * trend
      margin     = 1.96 * stddev * Math.sqrt(h)  # 95% CI
      month      = Date.current.next_month(h).beginning_of_month

      ForecastPoint.new(
        month: month.iso8601,
        forecasted_mrr: [forecasted.round(2), 0].max,
        lower_bound: [(forecasted - margin).round(2), 0].max,
        upper_bound: (forecasted + margin).round(2)
      )
    end

    Result.new(
      forecast: forecast,
      model_params: { alpha: @alpha, beta: @beta, final_level: level.round(2), final_trend: trend.round(2) },
      history_months_used: history.size
    )
  end

  private

  def fetch_monthly_mrr_history
    # Pull last 12 months of MRR from billing records
    start_date = 12.months.ago.beginning_of_month

    BillingRecord
      .where(organization: @organization)
      .where("billed_at >= ?", start_date)
      .where(status: "paid")
      .group("DATE_TRUNC('month', billed_at)")
      .order("DATE_TRUNC('month', billed_at)")
      .pluck(
        Arel.sql("DATE_TRUNC('month', billed_at) AS month"),
        Arel.sql("SUM(amount) AS mrr")
      )
      .map { |month, mrr| { month: month, mrr: mrr.to_f } }
  end

  def initialize_components(values)
    level = values.first
    trend = values.size > 1 ? (values.last - values.first) / (values.size - 1.0) : 0.0
    [level, trend]
  end

  def residual_stddev(values, final_level, final_trend)
    # One-step-ahead forecast errors for the last few data points
    return 0.0 if values.size < 2

    n       = [values.size, 5].min
    tail    = values.last(n)
    errors  = tail.each_with_index.map do |v, i|
      forecast_val = final_level + (i - n + 1) * final_trend
      (v - forecast_val).abs
    end
    mean_err = errors.sum / errors.size
    Math.sqrt(errors.sum { |e| (e - mean_err)**2 } / errors.size)
  end
end
