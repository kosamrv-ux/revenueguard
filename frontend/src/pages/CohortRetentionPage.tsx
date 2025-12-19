import React, { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { useAuthStore } from "../hooks/useAuthStore";
import { dashboardsApi } from "../api/endpoints";
import DashboardLayout from "../components/ui/DashboardLayout";
import clsx from "clsx";

type CohortRow = {
  cohort: string;
  cohort_size: number;
  retention: number[];
};

type CohortResponse = {
  data: CohortRow[];
  meta: {
    periods: number;
    generated_at: string;
  };
};

const PERIOD_OPTIONS = [
  { value: "3", label: "3 months" },
  { value: "6", label: "6 months" },
  { value: "12", label: "12 months" },
];

function retentionColor(pct: number): string {
  if (pct >= 90) return "bg-emerald-600 text-white";
  if (pct >= 75) return "bg-emerald-400 text-white";
  if (pct >= 60) return "bg-yellow-400 text-gray-900";
  if (pct >= 40) return "bg-orange-400 text-white";
  if (pct > 0) return "bg-red-500 text-white";
  return "bg-gray-100 text-gray-400";
}

export default function CohortRetentionPage() {
  const { activeOrgId } = useAuthStore();
  const [periods, setPeriods] = useState("3");

  const { data, isLoading, isError } = useQuery<CohortResponse>({
    queryKey: ["cohort", activeOrgId, periods],
    queryFn: () =>
      dashboardsApi.cohort(activeOrgId!, { periods }).then((r) => r.data),
    enabled: !!activeOrgId,
    staleTime: 60 * 60 * 1000,
  });

  const numPeriods = Number(periods);
  const monthHeaders = Array.from({ length: numPeriods + 1 }, (_, i) =>
    i === 0 ? "Month 0" : `+${i}m`
  );

  return (
    <DashboardLayout>
      <div className="space-y-6">
        <div className="flex items-center justify-between">
          <div>
            <h1 className="text-2xl font-bold text-gray-900">Cohort Retention</h1>
            <p className="text-sm text-gray-500 mt-1">
              Percentage of customers still active N months after signup
            </p>
          </div>
          <select
            value={periods}
            onChange={(e) => setPeriods(e.target.value)}
            className="rounded-md border border-gray-300 px-3 py-1.5 text-sm shadow-sm focus:outline-none focus:ring-2 focus:ring-indigo-500"
          >
            {PERIOD_OPTIONS.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        </div>

        {isLoading && (
          <div className="text-center py-20 text-gray-400">Loading cohort data…</div>
        )}

        {isError && (
          <div className="rounded-md bg-red-50 border border-red-200 p-4 text-sm text-red-700">
            Failed to load cohort retention data.
          </div>
        )}

        {data && (
          <div className="overflow-x-auto rounded-lg border border-gray-200 shadow-sm">
            <table className="min-w-full text-sm">
              <thead className="bg-gray-50 border-b border-gray-200">
                <tr>
                  <th className="px-4 py-3 text-left font-semibold text-gray-700 whitespace-nowrap">
                    Cohort
                  </th>
                  <th className="px-4 py-3 text-right font-semibold text-gray-700 whitespace-nowrap">
                    Customers
                  </th>
                  {monthHeaders.map((h) => (
                    <th
                      key={h}
                      className="px-3 py-3 text-center font-semibold text-gray-700 whitespace-nowrap"
                    >
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-gray-100">
                {data.data.map((row) => (
                  <tr key={row.cohort} className="hover:bg-gray-50">
                    <td className="px-4 py-3 font-mono font-medium text-gray-800">
                      {row.cohort}
                    </td>
                    <td className="px-4 py-3 text-right text-gray-600">
                      {row.cohort_size.toLocaleString()}
                    </td>
                    {Array.from({ length: numPeriods + 1 }).map((_, i) => {
                      const pct = row.retention[i];
                      if (pct === undefined) {
                        return (
                          <td
                            key={i}
                            className="px-3 py-3 text-center text-gray-300"
                          >
                            —
                          </td>
                        );
                      }
                      return (
                        <td key={i} className="px-1 py-1 text-center">
                          <span
                            className={clsx(
                              "inline-block rounded px-2 py-1 text-xs font-semibold tabular-nums w-14",
                              retentionColor(pct)
                            )}
                          >
                            {pct.toFixed(1)}%
                          </span>
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>

            {data.data.length === 0 && (
              <p className="py-12 text-center text-gray-400 text-sm">
                No cohort data available yet. Revenue events will appear here once
                customers have been active for at least one month.
              </p>
            )}
          </div>
        )}

        {data && (
          <p className="text-xs text-gray-400 text-right">
            Generated{" "}
            {new Date(data.meta.generated_at).toLocaleString(undefined, {
              dateStyle: "medium",
              timeStyle: "short",
            })}
          </p>
        )}
      </div>
    </DashboardLayout>
  );
}
