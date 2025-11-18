import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import {
  AreaChart,
  Area,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
} from "recharts";
import { format, parseISO } from "date-fns";
import { AlertTriangle, TrendingUp, Users, Bell } from "lucide-react";
import { MetricCard } from "@/components/ui/MetricCard";
import { dashboardsApi } from "@/api/endpoints";
import { useAuthStore } from "@/hooks/useAuthStore";
import type { DashboardPeriod } from "@/types";

const PERIODS: { value: DashboardPeriod; label: string }[] = [
  { value: "last_30d", label: "Last 30 days" },
  { value: "last_90d", label: "Last 90 days" },
  { value: "last_12m", label: "Last 12 months" },
  { value: "mtd", label: "Month to date" },
  { value: "ytd", label: "Year to date" },
];

function formatMrr(cents: number): string {
  const dollars = cents / 100;
  if (dollars >= 1_000_000) return `$${(dollars / 1_000_000).toFixed(1)}M`;
  if (dollars >= 1_000) return `$${(dollars / 1_000).toFixed(0)}K`;
  return `$${dollars.toFixed(0)}`;
}

function formatChartRevenue(value: number) {
  return `$${(value / 100).toFixed(0)}`;
}

export default function ExecutiveDashboardPage() {
  const activeOrgId = useAuthStore((s) => s.activeOrgId);
  const [period, setPeriod] = useState<DashboardPeriod>("last_30d");

  const {
    data,
    isLoading,
    isError,
    error,
  } = useQuery({
    queryKey: ["dashboard", "executive", activeOrgId, period],
    queryFn: () => dashboardsApi.executive(activeOrgId!, period),
    enabled: !!activeOrgId,
    refetchInterval: 5 * 60 * 1000, // Refresh every 5 minutes
  });

  const dashboard = data?.data;
  const meta = data?.meta;

  if (isLoading) {
    return (
      <div className="space-y-6">
        <DashboardSkeleton />
      </div>
    );
  }

  if (isError) {
    return (
      <div className="card border-red-800/50 bg-red-900/10">
        <p className="text-red-400">
          Failed to load dashboard:{" "}
          {error instanceof Error ? error.message : "Unknown error"}
        </p>
        <p className="text-slate-500 text-sm mt-1">
          Dashboard data may be cached. Retrying automatically.
        </p>
      </div>
    );
  }

  if (!dashboard) return null;

  const chartData = dashboard.revenueByDay.map((d) => ({
    date: format(parseISO(d.date), "MMM d"),
    revenue: d.revenueCents,
  }));

  return (
    <div className="space-y-6">
      {/* Page header */}
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-slate-100">
            Executive Dashboard
          </h1>
          {meta && (
            <p className="text-sm text-slate-500 mt-1">
              Generated {format(parseISO(meta.generatedAt), "MMM d, HH:mm")} ·
              Refreshes at {format(parseISO(meta.cachedUntil), "HH:mm")}
            </p>
          )}
        </div>

        {/* Period selector */}
        <div className="flex items-center gap-1 bg-slate-900 border border-slate-800 rounded-lg p-1">
          {PERIODS.map((p) => (
            <button
              key={p.value}
              onClick={() => setPeriod(p.value)}
              className={`px-3 py-1.5 text-xs font-medium rounded-md transition-colors ${
                period === p.value
                  ? "bg-indigo-500 text-white"
                  : "text-slate-400 hover:text-slate-200"
              }`}
            >
              {p.label}
            </button>
          ))}
        </div>
      </div>

      {/* Top-level metrics */}
      <div className="grid grid-cols-2 xl:grid-cols-4 gap-4">
        <MetricCard
          label="Monthly Recurring Revenue"
          value={formatMrr(dashboard.mrr.current)}
          changePct={dashboard.mrr.changePct}
          icon={<TrendingUp className="h-4 w-4" />}
        />
        <MetricCard
          label="Annual Recurring Revenue"
          value={formatMrr(dashboard.arr.current)}
          changePct={dashboard.arr.changePct}
          icon={<TrendingUp className="h-4 w-4" />}
        />
        <MetricCard
          label="Active Subscriptions"
          value={dashboard.activeSubscriptions.toLocaleString()}
          icon={<Users className="h-4 w-4" />}
        />
        <MetricCard
          label="Churn Rate"
          value={`${dashboard.churnRate.current.toFixed(1)}%`}
          trend={dashboard.churnRate.trend}
          highlight={dashboard.churnRate.current > 5 ? "danger" : undefined}
          icon={<AlertTriangle className="h-4 w-4" />}
        />
      </div>

      {/* Revenue waterfall row */}
      <div className="grid grid-cols-2 xl:grid-cols-4 gap-4">
        <MetricCard
          label="New Revenue"
          value={formatMrr(dashboard.newRevenueCents)}
          highlight="success"
        />
        <MetricCard
          label="Expansion Revenue"
          value={formatMrr(dashboard.expansionRevenueCents)}
          highlight="success"
        />
        <MetricCard
          label="Contraction"
          value={formatMrr(Math.abs(dashboard.contractionRevenueCents))}
          highlight="warning"
        />
        <MetricCard
          label="Churned Revenue"
          value={formatMrr(Math.abs(dashboard.churnedRevenueCents))}
          highlight="danger"
        />
      </div>

      {/* Revenue chart */}
      <div className="card">
        <h2 className="text-base font-semibold text-slate-200 mb-6">
          Revenue Over Time
        </h2>
        <ResponsiveContainer width="100%" height={280}>
          <AreaChart data={chartData}>
            <defs>
              <linearGradient id="revenueGradient" x1="0" y1="0" x2="0" y2="1">
                <stop offset="5%" stopColor="#6366f1" stopOpacity={0.3} />
                <stop offset="95%" stopColor="#6366f1" stopOpacity={0} />
              </linearGradient>
            </defs>
            <CartesianGrid strokeDasharray="3 3" stroke="#1e293b" />
            <XAxis
              dataKey="date"
              tick={{ fill: "#64748b", fontSize: 12 }}
              tickLine={false}
              axisLine={false}
            />
            <YAxis
              tickFormatter={formatChartRevenue}
              tick={{ fill: "#64748b", fontSize: 12 }}
              tickLine={false}
              axisLine={false}
            />
            <Tooltip
              contentStyle={{
                backgroundColor: "#0f172a",
                border: "1px solid #1e293b",
                borderRadius: "8px",
                color: "#e2e8f0",
              }}
              formatter={(value: number) => [
                `$${(value / 100).toLocaleString()}`,
                "Revenue",
              ]}
            />
            <Area
              type="monotone"
              dataKey="revenue"
              stroke="#6366f1"
              strokeWidth={2}
              fill="url(#revenueGradient)"
            />
          </AreaChart>
        </ResponsiveContainer>
      </div>

      {/* Alert summary */}
      {(dashboard.anomaliesLast7d > 0 || dashboard.unresolvedAlerts > 0) && (
        <div className="card border-orange-800/50 bg-orange-900/10">
          <div className="flex items-center gap-3">
            <Bell className="h-5 w-5 text-orange-400" />
            <div>
              <p className="text-sm font-medium text-orange-300">
                {dashboard.anomaliesLast7d} anomalies detected in the last 7
                days — {dashboard.unresolvedAlerts} unresolved alerts
              </p>
              <p className="text-xs text-slate-500 mt-0.5">
                Visit the Anomaly Detections page to review and acknowledge.
              </p>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

function DashboardSkeleton() {
  return (
    <>
      <div className="h-8 w-64 bg-slate-800 rounded animate-pulse" />
      <div className="grid grid-cols-2 xl:grid-cols-4 gap-4">
        {Array.from({ length: 4 }).map((_, i) => (
          <div key={i} className="card h-28 animate-pulse bg-slate-800/50" />
        ))}
      </div>
      <div className="card h-80 animate-pulse bg-slate-800/50" />
    </>
  );
}
