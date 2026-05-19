import { useState, useCallback, useMemo } from "react";
import { useSearchParams } from "react-router-dom";

export type SeverityFilter = "all" | "low" | "medium" | "high" | "critical";
export type AnomalyStatusFilter = "all" | "unacknowledged" | "acknowledged" | "false_positive";

export interface AnomalyFilters {
  severity: SeverityFilter;
  status: AnomalyStatusFilter;
  streamId: string;
  from: string;
  to: string;
}

const DEFAULT_FILTERS: AnomalyFilters = {
  severity: "all",
  status:   "all",
  streamId: "",
  from:     "",
  to:       "",
};

/**
 * useAnomalyFilters — manages anomaly list filters with URL persistence.
 *
 * Bug fixed 2026-05-19: filters were stored only in component state, so
 * refreshing the page or sharing a URL lost the filter context. QA reported
 * that after navigating away and back the list always reset to "all severities".
 *
 * Fix: serialise filters to URL search params so they survive navigation and
 * can be bookmarked / shared with teammates.
 */
export function useAnomalyFilters() {
  const [searchParams, setSearchParams] = useSearchParams();

  const filters: AnomalyFilters = useMemo(() => ({
    severity: (searchParams.get("severity") as SeverityFilter) || DEFAULT_FILTERS.severity,
    status:   (searchParams.get("status")   as AnomalyStatusFilter) || DEFAULT_FILTERS.status,
    streamId: searchParams.get("stream_id") || DEFAULT_FILTERS.streamId,
    from:     searchParams.get("from")      || DEFAULT_FILTERS.from,
    to:       searchParams.get("to")        || DEFAULT_FILTERS.to,
  }), [searchParams]);

  const setFilter = useCallback(<K extends keyof AnomalyFilters>(
    key: K,
    value: AnomalyFilters[K]
  ) => {
    setSearchParams((prev) => {
      const next = new URLSearchParams(prev);
      const paramKey = key === "streamId" ? "stream_id" : key;
      if (value && value !== "all") {
        next.set(paramKey, String(value));
      } else {
        next.delete(paramKey);
      }
      return next;
    }, { replace: true });
  }, [setSearchParams]);

  const resetFilters = useCallback(() => {
    setSearchParams({}, { replace: true });
  }, [setSearchParams]);

  const hasActiveFilters = useMemo(() =>
    Object.entries(filters).some(([, v]) => v && v !== "all"),
    [filters]
  );

  // Build the query params object for the API call
  const apiParams = useMemo(() => {
    const params: Record<string, string> = {};
    if (filters.severity !== "all") params.severity = filters.severity;
    if (filters.streamId)           params.stream_id = filters.streamId;
    if (filters.from)               params.from = filters.from;
    if (filters.to)                 params.to = filters.to;
    return params;
  }, [filters]);

  return { filters, setFilter, resetFilters, hasActiveFilters, apiParams };
}
