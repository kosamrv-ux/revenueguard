import { useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { format, parseISO } from "date-fns";
import {
  AlertTriangle,
  CheckCircle,
  XCircle,
  Filter,
} from "lucide-react";
import { SeverityBadge } from "@/components/ui/SeverityBadge";
import { anomaliesApi } from "@/api/endpoints";
import { useAuthStore } from "@/hooks/useAuthStore";
import { extractApiError } from "@/api/client";
import type { AnomalyFilters, AnomalyType } from "@/types";

const ANOMALY_TYPE_LABELS: Record<AnomalyType, string> = {
  revenue_dip: "Revenue Dip",
  churn_spike: "Churn Spike",
  billing_failure: "Billing Failure",
  unexpected_surge: "Unexpected Surge",
  mrr_drop: "MRR Drop",
};

export default function AnomaliesPage() {
  const activeOrgId = useAuthStore((s) => s.activeOrgId);
  const queryClient = useQueryClient();

  const [filters, setFilters] = useState<AnomalyFilters>({
    page: 1,
    perPage: 25,
  });
  const [showUnacknowledgedOnly, setShowUnacknowledgedOnly] = useState(false);

  const effectiveFilters = {
    ...filters,
    unacknowledged: showUnacknowledgedOnly || undefined,
  };

  const { data, isLoading, isError } = useQuery({
    queryKey: ["anomalies", activeOrgId, effectiveFilters],
    queryFn: () => anomaliesApi.list(activeOrgId!, effectiveFilters),
    enabled: !!activeOrgId,
  });

  const acknowledgeMutation = useMutation({
    mutationFn: ({ id, notes }: { id: number; notes?: string }) =>
      anomaliesApi.acknowledge(activeOrgId!, id, notes),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["anomalies", activeOrgId] });
      queryClient.invalidateQueries({ queryKey: ["dashboard"] });
    },
  });

  const falsePositiveMutation = useMutation({
    mutationFn: (id: number) =>
      anomaliesApi.markFalsePositive(activeOrgId!, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["anomalies", activeOrgId] });
    },
  });

  const anomalies = data?.data ?? [];
  const meta = data?.meta;

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-slate-100">
            Anomaly Detections
          </h1>
          {meta && (
            <p className="text-sm text-slate-500 mt-1">
              {meta.total.toLocaleString()} total ·{" "}
              {(meta as { unacknowledged_count?: number }).unacknowledged_count ?? 0} unacknowledged
            </p>
          )}
        </div>

        <div className="flex items-center gap-3">
          <label className="flex items-center gap-2 text-sm text-slate-400 cursor-pointer">
            <input
              type="checkbox"
              checked={showUnacknowledgedOnly}
              onChange={(e) => setShowUnacknowledgedOnly(e.target.checked)}
              className="rounded border-slate-600 bg-slate-800 text-indigo-500"
            />
            Unacknowledged only
          </label>

          <select
            value={filters.severity ?? ""}
            onChange={(e) =>
              setFilters((prev) => ({
                ...prev,
                severity: e.target.value || undefined,
                page: 1,
              }))
            }
            className="bg-slate-800 border border-slate-700 text-slate-300 text-sm rounded-lg px-3 py-2"
          >
            <option value="">All severities</option>
            <option value="critical">Critical</option>
            <option value="high">High</option>
            <option value="medium">Medium</option>
            <option value="low">Low</option>
          </select>
        </div>
      </div>

      {/* Error */}
      {isError && (
        <div className="card border-red-800/50 bg-red-900/10">
          <p className="text-red-400 text-sm">
            Failed to load anomaly detections. Please refresh.
          </p>
        </div>
      )}

      {/* Table */}
      <div className="card p-0 overflow-hidden">
        <table className="w-full">
          <thead>
            <tr className="border-b border-slate-800">
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Type
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Severity
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Deviation
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Z-Score
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Detected
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Status
              </th>
              <th className="text-right text-xs font-medium text-slate-500 px-6 py-3">
                Actions
              </th>
            </tr>
          </thead>
          <tbody>
            {isLoading
              ? Array.from({ length: 5 }).map((_, i) => (
                  <tr key={i} className="border-b border-slate-800/50">
                    <td colSpan={7} className="px-6 py-4">
                      <div className="h-4 bg-slate-800 rounded animate-pulse" />
                    </td>
                  </tr>
                ))
              : anomalies.map((anomaly) => (
                  <tr
                    key={anomaly.id}
                    className="border-b border-slate-800/50 hover:bg-slate-800/30 transition-colors"
                  >
                    <td className="px-6 py-4">
                      <div className="flex items-center gap-2">
                        <AlertTriangle
                          className={`h-4 w-4 ${
                            anomaly.severity === "critical"
                              ? "text-red-400"
                              : anomaly.severity === "high"
                              ? "text-orange-400"
                              : "text-yellow-400"
                          }`}
                        />
                        <span className="text-sm text-slate-200">
                          {ANOMALY_TYPE_LABELS[anomaly.anomalyType]}
                        </span>
                      </div>
                    </td>
                    <td className="px-6 py-4">
                      <SeverityBadge severity={anomaly.severity} />
                    </td>
                    <td className="px-6 py-4">
                      <span className="text-sm text-slate-300">
                        {anomaly.deviationDescription}
                      </span>
                    </td>
                    <td className="px-6 py-4">
                      <span className="text-sm font-mono text-slate-400">
                        {anomaly.zScore != null
                          ? anomaly.zScore.toFixed(2)
                          : "—"}
                      </span>
                    </td>
                    <td className="px-6 py-4">
                      <span className="text-sm text-slate-400">
                        {format(parseISO(anomaly.detectedAt), "MMM d, HH:mm")}
                      </span>
                    </td>
                    <td className="px-6 py-4">
                      {anomaly.falsePositive ? (
                        <span className="text-xs text-slate-500">
                          False positive
                        </span>
                      ) : anomaly.acknowledged ? (
                        <span className="flex items-center gap-1 text-xs text-green-400">
                          <CheckCircle className="h-3 w-3" />
                          Acknowledged
                        </span>
                      ) : (
                        <span className="flex items-center gap-1 text-xs text-yellow-400">
                          <AlertTriangle className="h-3 w-3" />
                          Needs review
                        </span>
                      )}
                    </td>
                    <td className="px-6 py-4">
                      {!anomaly.acknowledged && !anomaly.falsePositive && (
                        <div className="flex items-center justify-end gap-2">
                          <button
                            onClick={() =>
                              acknowledgeMutation.mutate({ id: anomaly.id })
                            }
                            disabled={acknowledgeMutation.isPending}
                            className="flex items-center gap-1 px-2 py-1 text-xs text-green-400 border border-green-800/50 rounded hover:bg-green-900/20 transition-colors disabled:opacity-50"
                          >
                            <CheckCircle className="h-3 w-3" />
                            Acknowledge
                          </button>
                          <button
                            onClick={() =>
                              falsePositiveMutation.mutate(anomaly.id)
                            }
                            disabled={falsePositiveMutation.isPending}
                            className="flex items-center gap-1 px-2 py-1 text-xs text-slate-400 border border-slate-700 rounded hover:bg-slate-800 transition-colors disabled:opacity-50"
                          >
                            <XCircle className="h-3 w-3" />
                            False positive
                          </button>
                        </div>
                      )}
                    </td>
                  </tr>
                ))}

            {!isLoading && anomalies.length === 0 && (
              <tr>
                <td colSpan={7} className="px-6 py-12 text-center">
                  <CheckCircle className="h-8 w-8 text-green-500 mx-auto mb-3" />
                  <p className="text-slate-400">
                    No anomalies detected for the current filters.
                  </p>
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>

      {/* Pagination */}
      {meta && meta.pages > 1 && (
        <div className="flex items-center justify-between">
          <p className="text-sm text-slate-500">
            Page {meta.page} of {meta.pages} · {meta.total} total
          </p>
          <div className="flex gap-2">
            <button
              onClick={() =>
                setFilters((prev) => ({ ...prev, page: (prev.page ?? 1) - 1 }))
              }
              disabled={(filters.page ?? 1) <= 1}
              className="px-3 py-1.5 text-sm border border-slate-700 rounded text-slate-400 hover:text-slate-200 disabled:opacity-30"
            >
              Previous
            </button>
            <button
              onClick={() =>
                setFilters((prev) => ({ ...prev, page: (prev.page ?? 1) + 1 }))
              }
              disabled={(filters.page ?? 1) >= meta.pages}
              className="px-3 py-1.5 text-sm border border-slate-700 rounded text-slate-400 hover:text-slate-200 disabled:opacity-30"
            >
              Next
            </button>
          </div>
        </div>
      )}

      {/* Mutation errors */}
      {acknowledgeMutation.isError && (
        <div className="card border-red-800/50 bg-red-900/10">
          <p className="text-red-400 text-sm">
            {extractApiError(acknowledgeMutation.error)}
          </p>
        </div>
      )}
    </div>
  );
}
