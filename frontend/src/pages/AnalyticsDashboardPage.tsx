import { useState, useEffect } from "react";
import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
  LineChart,
  Line,
  Legend,
} from "recharts";
import { useAuth } from "@/contexts/AuthContext";
import { apiClient } from "@/api/client";

interface MonthlyRevenue {
  month: string;
  stream_name: string;
  mrr: number;
}

interface AnomalyRate {
  week: string;
  total_events: number;
  anomaly_events: number;
  anomaly_rate: number;
}

interface TopStream {
  revenue_stream_id: number;
  stream_name: string;
  mrr: number;
  event_count: number;
}

function formatMRR(v: number) {
  if (v >= 1_000_000) return `$${(v / 1_000_000).toFixed(1)}M`;
  if (v >= 1_000) return `$${(v / 1_000).toFixed(0)}K`;
  return `$${v.toFixed(0)}`;
}

export default function AnalyticsDashboardPage() {
  const { activeOrgId } = useAuth();
  const [monthlyRevenue, setMonthlyRevenue] = useState<MonthlyRevenue[]>([]);
  const [anomalyRate, setAnomalyRate] = useState<AnomalyRate[]>([]);
  const [topStreams, setTopStreams] = useState<TopStream[]>([]);
  const [isLoading, setIsLoading] = useState(true);

  useEffect(() => {
    if (!activeOrgId) return;
    setIsLoading(true);

    Promise.all([
      apiClient.get(`/api/v1/organizations/${activeOrgId}/dashboards/analytics/monthly_revenue`),
      apiClient.get(`/api/v1/organizations/${activeOrgId}/dashboards/analytics/anomaly_rate`),
      apiClient.get(`/api/v1/organizations/${activeOrgId}/dashboards/analytics/top_streams`),
    ])
      .then(([revenueRes, anomalyRes, streamsRes]) => {
        setMonthlyRevenue(revenueRes.data.data ?? []);
        setAnomalyRate(anomalyRes.data.data ?? []);
        setTopStreams(streamsRes.data.data ?? []);
      })
      .finally(() => setIsLoading(false));
  }, [activeOrgId]);

  // Aggregate monthly revenue into chart-friendly format
  const revenueByMonth = monthlyRevenue.reduce<Record<string, number>>((acc, row) => {
    const month = row.month?.slice(0, 7) ?? "unknown";
    acc[month] = (acc[month] ?? 0) + Number(row.mrr);
    return acc;
  }, {});
  const revenueChartData = Object.entries(revenueByMonth)
    .map(([month, mrr]) => ({ month, mrr }))
    .sort((a, b) => a.month.localeCompare(b.month))
    .slice(-12);

  if (isLoading) {
    return (
      <div className="flex items-center justify-center h-64 text-slate-500">
        Loading analytics…
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-semibold text-slate-100">Analytics</h1>
        <p className="text-sm text-slate-400 mt-0.5">ClickHouse-powered revenue time-series analytics</p>
      </div>

      <div className="grid grid-cols-1 xl:grid-cols-2 gap-6">
        {/* Monthly MRR trend */}
        <div className="card">
          <h2 className="text-base font-medium text-slate-200 mb-4">Monthly MRR Trend</h2>
          <ResponsiveContainer width="100%" height={240}>
            <BarChart data={revenueChartData}>
              <CartesianGrid strokeDasharray="3 3" stroke="#1e293b" />
              <XAxis dataKey="month" tick={{ fill: "#94a3b8", fontSize: 11 }} />
              <YAxis tickFormatter={formatMRR} tick={{ fill: "#94a3b8", fontSize: 11 }} />
              <Tooltip
                contentStyle={{ backgroundColor: "#0f172a", border: "1px solid #1e293b" }}
                formatter={(v: number) => formatMRR(v)}
              />
              <Bar dataKey="mrr" fill="#6366f1" radius={[3, 3, 0, 0]} name="MRR" />
            </BarChart>
          </ResponsiveContainer>
        </div>

        {/* Anomaly rate over time */}
        <div className="card">
          <h2 className="text-base font-medium text-slate-200 mb-4">Anomaly Rate (weekly %)</h2>
          <ResponsiveContainer width="100%" height={240}>
            <LineChart data={anomalyRate}>
              <CartesianGrid strokeDasharray="3 3" stroke="#1e293b" />
              <XAxis dataKey="week" tick={{ fill: "#94a3b8", fontSize: 11 }} />
              <YAxis unit="%" tick={{ fill: "#94a3b8", fontSize: 11 }} />
              <Tooltip
                contentStyle={{ backgroundColor: "#0f172a", border: "1px solid #1e293b" }}
                formatter={(v: number) => `${v}%`}
              />
              <Legend />
              <Line
                type="monotone"
                dataKey="anomaly_rate"
                stroke="#f59e0b"
                strokeWidth={2}
                dot={false}
                name="Anomaly Rate %"
              />
            </LineChart>
          </ResponsiveContainer>
        </div>
      </div>

      {/* Top streams table */}
      <div className="card">
        <h2 className="text-base font-medium text-slate-200 mb-4">
          Top Revenue Streams — Current Month
        </h2>
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-slate-800">
                <th className="text-left py-2 px-3 text-slate-400 font-medium">Stream</th>
                <th className="text-right py-2 px-3 text-slate-400 font-medium">MRR</th>
                <th className="text-right py-2 px-3 text-slate-400 font-medium">Events</th>
              </tr>
            </thead>
            <tbody>
              {topStreams.map((stream) => (
                <tr key={stream.revenue_stream_id} className="border-b border-slate-800/50">
                  <td className="py-2.5 px-3 text-slate-200">{stream.stream_name}</td>
                  <td className="py-2.5 px-3 text-right font-medium text-indigo-400">
                    {formatMRR(Number(stream.mrr))}
                  </td>
                  <td className="py-2.5 px-3 text-right text-slate-400">
                    {Number(stream.event_count).toLocaleString()}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}
