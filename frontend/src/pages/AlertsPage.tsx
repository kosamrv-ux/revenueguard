import { useState, useEffect, useCallback } from "react";
import { Bell, CheckCircle, XCircle, Filter, RefreshCw } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { apiClient } from "@/api/client";
import { SeverityBadge } from "@/components/ui/SeverityBadge";

interface Alert {
  id: number;
  channel: string;
  severity: "critical" | "high" | "medium" | "low";
  status: "pending" | "sent" | "resolved";
  sent_at: string | null;
  resolved_at: string | null;
  message: string | null;
  anomaly_type: string | null;
  revenue_stream_name: string | null;
}

const STATUS_TABS = [
  { id: "all", label: "All" },
  { id: "pending", label: "Pending" },
  { id: "sent", label: "Sent" },
  { id: "resolved", label: "Resolved" },
] as const;

const SEVERITY_FILTER_OPTIONS = ["all", "critical", "high", "medium", "low"] as const;

export default function AlertsPage() {
  const { activeOrgId } = useAuth();
  const [alerts, setAlerts] = useState<Alert[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [statusTab, setStatusTab] = useState<"all" | "pending" | "sent" | "resolved">("all");
  const [severityFilter, setSeverityFilter] = useState<string>("all");
  const [resolvingId, setResolvingId] = useState<number | null>(null);

  const fetchAlerts = useCallback(() => {
    if (!activeOrgId) return;
    setIsLoading(true);
    const params = new URLSearchParams();
    if (statusTab !== "all") params.set("status", statusTab);
    if (severityFilter !== "all") params.set("severity", severityFilter);

    apiClient
      .get(`/api/v1/organizations/${activeOrgId}/alerts?${params}`)
      .then((res) => {
        const raw = res.data.data ?? [];
        setAlerts(raw.map((d: { id: number; attributes: Omit<Alert, "id"> }) => ({ id: d.id, ...d.attributes })));
      })
      .finally(() => setIsLoading(false));
  }, [activeOrgId, statusTab, severityFilter]);

  useEffect(() => {
    fetchAlerts();
  }, [fetchAlerts]);

  const handleResolve = async (alertId: number) => {
    if (!activeOrgId) return;
    setResolvingId(alertId);
    try {
      await apiClient.post(`/api/v1/organizations/${activeOrgId}/alerts/${alertId}/resolve`);
      setAlerts((prev) =>
        prev.map((a) => (a.id === alertId ? { ...a, status: "resolved", resolved_at: new Date().toISOString() } : a))
      );
    } finally {
      setResolvingId(null);
    }
  };

  const criticalCount = alerts.filter((a) => a.severity === "critical" && a.status !== "resolved").length;

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-semibold text-slate-100 flex items-center gap-2">
            <Bell className="h-6 w-6 text-indigo-400" />
            Alerts
            {criticalCount > 0 && (
              <span className="bg-red-500 text-white text-xs font-bold px-2 py-0.5 rounded-full">
                {criticalCount} critical
              </span>
            )}
          </h1>
          <p className="text-sm text-slate-400 mt-0.5">
            Revenue anomaly alerts dispatched across notification channels
          </p>
        </div>
        <button
          onClick={fetchAlerts}
          className="flex items-center gap-1.5 px-3 py-2 bg-slate-800 hover:bg-slate-700 text-slate-300 rounded-lg text-sm transition-colors"
        >
          <RefreshCw className="h-4 w-4" />
          Refresh
        </button>
      </div>

      {/* Filters */}
      <div className="flex items-center gap-4">
        <div className="flex rounded-lg border border-slate-800 overflow-hidden">
          {STATUS_TABS.map((tab) => (
            <button
              key={tab.id}
              onClick={() => setStatusTab(tab.id)}
              className={`px-4 py-2 text-sm font-medium transition-colors ${
                statusTab === tab.id
                  ? "bg-slate-700 text-slate-100"
                  : "text-slate-400 hover:text-slate-200"
              }`}
            >
              {tab.label}
            </button>
          ))}
        </div>
        <div className="flex items-center gap-2">
          <Filter className="h-4 w-4 text-slate-500" />
          <select
            value={severityFilter}
            onChange={(e) => setSeverityFilter(e.target.value)}
            className="bg-slate-800 border border-slate-700 text-slate-300 text-sm rounded-lg px-3 py-2"
          >
            {SEVERITY_FILTER_OPTIONS.map((s) => (
              <option key={s} value={s}>
                {s === "all" ? "All severities" : s.charAt(0).toUpperCase() + s.slice(1)}
              </option>
            ))}
          </select>
        </div>
      </div>

      {/* Alert list */}
      <div className="card divide-y divide-slate-800">
        {isLoading ? (
          <div className="py-12 text-center text-slate-500">Loading alerts…</div>
        ) : alerts.length === 0 ? (
          <div className="py-12 text-center text-slate-500">
            <CheckCircle className="h-8 w-8 text-green-400 mx-auto mb-2" />
            No alerts match the current filter
          </div>
        ) : (
          alerts.map((alert) => (
            <div key={alert.id} className="p-4 flex items-center justify-between hover:bg-slate-800/30">
              <div className="flex items-start gap-4">
                <SeverityBadge severity={alert.severity} />
                <div>
                  <p className="text-sm font-medium text-slate-200">
                    {alert.anomaly_type?.replace(/_/g, " ") ?? "Anomaly alert"}
                    {alert.revenue_stream_name && (
                      <span className="text-slate-400 font-normal ml-1">
                        · {alert.revenue_stream_name}
                      </span>
                    )}
                  </p>
                  <p className="text-xs text-slate-500 mt-0.5">
                    Channel: <span className="capitalize">{alert.channel}</span>
                    {alert.sent_at && (
                      <> · Sent {new Date(alert.sent_at).toLocaleString()}</>
                    )}
                  </p>
                  {alert.message && (
                    <p className="text-xs text-slate-400 mt-1 italic">{alert.message}</p>
                  )}
                </div>
              </div>
              <div className="flex items-center gap-2 ml-4 flex-shrink-0">
                {alert.status === "resolved" ? (
                  <span className="flex items-center gap-1 text-xs text-green-400">
                    <CheckCircle className="h-3.5 w-3.5" /> Resolved
                  </span>
                ) : (
                  <button
                    onClick={() => handleResolve(alert.id)}
                    disabled={resolvingId === alert.id}
                    className="flex items-center gap-1 px-3 py-1.5 text-xs bg-slate-700 hover:bg-slate-600 text-slate-300 rounded-md transition-colors disabled:opacity-50"
                  >
                    <XCircle className="h-3.5 w-3.5" />
                    {resolvingId === alert.id ? "Resolving…" : "Resolve"}
                  </button>
                )}
              </div>
            </div>
          ))
        )}
      </div>
    </div>
  );
}
