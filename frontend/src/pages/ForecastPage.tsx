import { useState, useEffect } from "react";
import { TrendingUp, TrendingDown, Minus, AlertTriangle } from "lucide-react";
import {
  LineChart,
  Line,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  Legend,
  ResponsiveContainer,
  ReferenceLine,
} from "recharts";
import { useAuth } from "@/contexts/AuthContext";
import { apiClient } from "@/api/client";
import { MetricCard } from "@/components/ui/MetricCard";

interface ForecastPoint {
  month: string;
  forecasted_mrr: number;
  lower_bound: number;
  upper_bound: number;
}

interface ChurnRisk {
  score: number;
  tier: "healthy" | "at_risk" | "critical";
  signals: Record<string, number>;
}

interface ForecastData {
  forecast: ForecastPoint[];
  churn_risk: ChurnRisk;
  model_params: Record<string, number>;
  history_months_used: number;
}

const TIER_CONFIG = {
  healthy: { label: "Healthy", color: "text-green-400", bg: "bg-green-900/20", border: "border-green-800/50" },
  at_risk: { label: "At Risk", color: "text-yellow-400", bg: "bg-yellow-900/20", border: "border-yellow-800/50" },
  critical: { label: "Critical", color: "text-red-400", bg: "bg-red-900/20", border: "border-red-800/50" },
};

function formatMRR(value: number): string {
  if (value >= 1_000_000) return `$${(value / 1_000_000).toFixed(1)}M`;
  if (value >= 1_000) return `$${(value / 1_000).toFixed(0)}K`;
  return `$${value.toFixed(0)}`;
}

export default function ForecastPage() {
  const { activeOrgId } = useAuth();
  const [data, setData] = useState<ForecastData | null>(null);
  const [horizon, setHorizon] = useState(3);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!activeOrgId) return;
    setIsLoading(true);
    apiClient
      .get(`/api/v1/organizations/${activeOrgId}/dashboards/forecast?horizon_months=${horizon}`)
      .then((res) => setData(res.data.data))
      .catch(() => setError("Failed to load forecast data"))
      .finally(() => setIsLoading(false));
  }, [activeOrgId, horizon]);

  const churn = data?.churn_risk;
  const tierConfig = churn ? TIER_CONFIG[churn.tier] : null;

  const TrendIcon =
    churn?.signals?.mrr_trend_pct != null
      ? churn.signals.mrr_trend_pct > 0
        ? TrendingUp
        : churn.signals.mrr_trend_pct < 0
        ? TrendingDown
        : Minus
      : Minus;

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-semibold text-slate-100">Revenue Forecast</h1>
          <p className="text-sm text-slate-400 mt-0.5">
            MRR projection with confidence intervals and churn risk signals
          </p>
        </div>
        <div className="flex items-center gap-2">
          <span className="text-sm text-slate-400">Horizon:</span>
          {[1, 3, 6].map((m) => (
            <button
              key={m}
              onClick={() => setHorizon(m)}
              className={`px-3 py-1.5 text-sm rounded-md font-medium transition-colors ${
                horizon === m
                  ? "bg-indigo-600 text-white"
                  : "bg-slate-800 text-slate-400 hover:text-slate-200"
              }`}
            >
              {m}M
            </button>
          ))}
        </div>
      </div>

      {error && (
        <div className="flex items-center gap-2 p-4 bg-red-900/20 border border-red-800/50 rounded-lg text-red-400">
          <AlertTriangle className="h-4 w-4 flex-shrink-0" />
          {error}
        </div>
      )}

      {/* Churn risk banner */}
      {churn && tierConfig && (
        <div className={`p-4 rounded-lg border ${tierConfig.bg} ${tierConfig.border}`}>
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-3">
              <TrendIcon className={`h-5 w-5 ${tierConfig.color}`} />
              <div>
                <span className={`font-semibold ${tierConfig.color}`}>
                  Churn Risk: {tierConfig.label}
                </span>
                <span className="text-slate-400 ml-2 text-sm">
                  Score: {(churn.score * 100).toFixed(0)}%
                </span>
              </div>
            </div>
            <div className="flex gap-4 text-sm text-slate-400">
              <span>
                Payment failures:{" "}
                <span className="text-slate-200">
                  {((churn.signals.payment_failure_rate ?? 0) * 100).toFixed(1)}%
                </span>
              </span>
              <span>
                Last payment:{" "}
                <span className="text-slate-200">
                  {churn.signals.days_since_last_payment ?? "—"} days ago
                </span>
              </span>
            </div>
          </div>
        </div>
      )}

      {/* Forecast chart */}
      <div className="card">
        <h2 className="text-lg font-medium text-slate-200 mb-4">MRR Forecast</h2>
        {isLoading ? (
          <div className="h-64 flex items-center justify-center text-slate-500">
            Loading forecast…
          </div>
        ) : data?.forecast.length ? (
          <ResponsiveContainer width="100%" height={300}>
            <LineChart data={data.forecast} margin={{ top: 5, right: 20, left: 0, bottom: 5 }}>
              <CartesianGrid strokeDasharray="3 3" stroke="#1e293b" />
              <XAxis dataKey="month" tick={{ fill: "#94a3b8", fontSize: 12 }} />
              <YAxis tickFormatter={formatMRR} tick={{ fill: "#94a3b8", fontSize: 12 }} />
              <Tooltip
                contentStyle={{ backgroundColor: "#0f172a", border: "1px solid #1e293b" }}
                formatter={(v: number) => formatMRR(v)}
              />
              <Legend />
              <ReferenceLine y={0} stroke="#334155" />
              <Line
                type="monotone"
                dataKey="forecasted_mrr"
                stroke="#6366f1"
                strokeWidth={2}
                name="Forecasted MRR"
                dot={{ r: 4, fill: "#6366f1" }}
              />
              <Line
                type="monotone"
                dataKey="upper_bound"
                stroke="#4f46e5"
                strokeDasharray="4 4"
                strokeWidth={1}
                name="Upper 95% CI"
                dot={false}
              />
              <Line
                type="monotone"
                dataKey="lower_bound"
                stroke="#4f46e5"
                strokeDasharray="4 4"
                strokeWidth={1}
                name="Lower 95% CI"
                dot={false}
              />
            </LineChart>
          </ResponsiveContainer>
        ) : (
          <div className="h-64 flex items-center justify-center text-slate-500">
            Insufficient billing history for forecast (minimum 3 months required)
          </div>
        )}
      </div>

      {/* Forecast table */}
      {data?.forecast.length ? (
        <div className="card overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-slate-800">
                <th className="text-left py-3 px-4 text-slate-400 font-medium">Month</th>
                <th className="text-right py-3 px-4 text-slate-400 font-medium">Forecasted MRR</th>
                <th className="text-right py-3 px-4 text-slate-400 font-medium">Lower Bound</th>
                <th className="text-right py-3 px-4 text-slate-400 font-medium">Upper Bound</th>
              </tr>
            </thead>
            <tbody>
              {data.forecast.map((row, i) => (
                <tr key={i} className="border-b border-slate-800/50 hover:bg-slate-800/30">
                  <td className="py-3 px-4 text-slate-200">{row.month}</td>
                  <td className="py-3 px-4 text-right font-medium text-indigo-400">
                    {formatMRR(row.forecasted_mrr)}
                  </td>
                  <td className="py-3 px-4 text-right text-slate-400">
                    {formatMRR(row.lower_bound)}
                  </td>
                  <td className="py-3 px-4 text-right text-slate-400">
                    {formatMRR(row.upper_bound)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
    </div>
  );
}
