import { type ReactNode } from "react";
import { TrendingUp, TrendingDown, Minus } from "lucide-react";
import { clsx } from "clsx";

interface MetricCardProps {
  label: string;
  value: string | number;
  subValue?: string;
  changePct?: number;
  trend?: "improving" | "worsening" | "stable";
  icon?: ReactNode;
  className?: string;
  highlight?: "danger" | "warning" | "success";
}

function formatChangePct(pct: number): string {
  const sign = pct >= 0 ? "+" : "";
  return `${sign}${pct.toFixed(1)}%`;
}

export function MetricCard({
  label,
  value,
  subValue,
  changePct,
  trend,
  icon,
  className,
  highlight,
}: MetricCardProps) {
  const isPositiveChange = changePct !== undefined && changePct >= 0;

  return (
    <div
      className={clsx(
        "card",
        highlight === "danger" && "border-red-800/50 bg-red-900/10",
        highlight === "warning" && "border-yellow-800/50 bg-yellow-900/10",
        highlight === "success" && "border-green-800/50 bg-green-900/10",
        className
      )}
    >
      <div className="flex items-start justify-between">
        <div className="flex-1">
          <p className="metric-label">{label}</p>
          <p className="metric-value">{value}</p>
          {subValue && (
            <p className="text-sm text-slate-500 mt-0.5">{subValue}</p>
          )}
        </div>
        {icon && (
          <div className="p-2 bg-slate-800 rounded-lg text-slate-400">{icon}</div>
        )}
      </div>

      {(changePct !== undefined || trend) && (
        <div className="mt-4 flex items-center gap-2">
          {changePct !== undefined && (
            <span
              className={clsx(
                "flex items-center gap-1 text-sm font-medium",
                isPositiveChange ? "text-green-400" : "text-red-400"
              )}
            >
              {isPositiveChange ? (
                <TrendingUp className="h-4 w-4" />
              ) : (
                <TrendingDown className="h-4 w-4" />
              )}
              {formatChangePct(changePct)}
            </span>
          )}
          {trend && (
            <span
              className={clsx(
                "text-xs",
                trend === "improving" && "text-green-400",
                trend === "worsening" && "text-red-400",
                trend === "stable" && "text-slate-500"
              )}
            >
              {trend === "improving" && "Improving"}
              {trend === "worsening" && "Worsening"}
              {trend === "stable" && (
                <span className="flex items-center gap-1">
                  <Minus className="h-3 w-3" /> Stable
                </span>
              )}
            </span>
          )}
          <span className="text-xs text-slate-600">vs prev period</span>
        </div>
      )}
    </div>
  );
}
