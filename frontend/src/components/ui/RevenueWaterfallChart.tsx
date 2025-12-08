/**
 * RevenueWaterfallChart — Domain-specific component for visualizing
 * MRR movement: New → Expansion → Contraction → Churn → Net
 *
 * Uses Recharts BarChart with custom positive/negative coloring.
 */

import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
  Cell,
  ReferenceLine,
} from "recharts";

interface WaterfallEntry {
  label: string;
  value: number;       // in cents
  isTotal?: boolean;
  isNegative?: boolean;
}

interface RevenueWaterfallChartProps {
  newRevenueCents: number;
  expansionRevenueCents: number;
  contractionRevenueCents: number;
  churnedRevenueCents: number;
  currency?: string;
}

function formatCents(cents: number): string {
  const dollars = Math.abs(cents) / 100;
  if (dollars >= 1_000_000) return `$${(dollars / 1_000_000).toFixed(1)}M`;
  if (dollars >= 1_000) return `$${(dollars / 1_000).toFixed(0)}K`;
  return `$${dollars.toFixed(0)}`;
}

const COLORS = {
  positive: "#22c55e",
  negative: "#ef4444",
  neutral: "#6366f1",
};

export function RevenueWaterfallChart({
  newRevenueCents,
  expansionRevenueCents,
  contractionRevenueCents,
  churnedRevenueCents,
}: RevenueWaterfallChartProps) {
  const netCents =
    newRevenueCents + expansionRevenueCents + contractionRevenueCents + churnedRevenueCents;

  const data: WaterfallEntry[] = [
    { label: "New", value: newRevenueCents },
    { label: "Expansion", value: expansionRevenueCents },
    { label: "Contraction", value: contractionRevenueCents, isNegative: true },
    { label: "Churned", value: churnedRevenueCents, isNegative: true },
    { label: "Net MRR", value: netCents, isTotal: true },
  ];

  const getColor = (entry: WaterfallEntry) => {
    if (entry.isTotal) return COLORS.neutral;
    return entry.isNegative ? COLORS.negative : COLORS.positive;
  };

  return (
    <div className="card">
      <h2 className="text-base font-semibold text-slate-200 mb-6">
        MRR Movement
      </h2>

      <ResponsiveContainer width="100%" height={240}>
        <BarChart data={data} barCategoryGap="30%">
          <CartesianGrid strokeDasharray="3 3" stroke="#1e293b" />
          <XAxis
            dataKey="label"
            tick={{ fill: "#64748b", fontSize: 12 }}
            tickLine={false}
            axisLine={false}
          />
          <YAxis
            tickFormatter={(v) => formatCents(v)}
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
            formatter={(value: number, _name, props) => {
              const entry = data.find((d) => d.label === props.payload?.label);
              const prefix = entry?.isNegative ? "-" : "+";
              return [`${prefix}${formatCents(value)}`, "Revenue"];
            }}
          />
          <ReferenceLine y={0} stroke="#334155" />
          <Bar dataKey="value" radius={[4, 4, 0, 0]}>
            {data.map((entry) => (
              <Cell key={entry.label} fill={getColor(entry)} fillOpacity={0.85} />
            ))}
          </Bar>
        </BarChart>
      </ResponsiveContainer>

      {/* Legend */}
      <div className="flex items-center justify-center gap-6 mt-4">
        <span className="flex items-center gap-1.5 text-xs text-slate-500">
          <span className="h-2 w-2 rounded-full bg-green-500" />
          Positive
        </span>
        <span className="flex items-center gap-1.5 text-xs text-slate-500">
          <span className="h-2 w-2 rounded-full bg-red-500" />
          Negative
        </span>
        <span className="flex items-center gap-1.5 text-xs text-slate-500">
          <span className="h-2 w-2 rounded-full bg-indigo-500" />
          Net
        </span>
      </div>
    </div>
  );
}
