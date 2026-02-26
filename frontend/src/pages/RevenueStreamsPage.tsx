import { useState, useEffect, useCallback } from "react";
import { TrendingUp, Plus, Archive, Upload, ChevronDown } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { apiClient } from "@/api/client";

interface RevenueStream {
  id: number;
  name: string;
  provider: string;
  currency: string;
  status: "active" | "archived";
  is_primary: boolean;
  stream_type?: string;
  billing_interval?: string;
}

const STREAM_TYPE_LABELS: Record<string, string> = {
  subscription: "Subscription",
  one_time: "One-Time",
  usage_based: "Usage-Based",
  metered: "Metered",
};

export default function RevenueStreamsPage() {
  const { activeOrgId } = useAuth();
  const [streams, setStreams] = useState<RevenueStream[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [showArchived, setShowArchived] = useState(false);
  const [archivingId, setArchivingId] = useState<number | null>(null);
  const [importStatus, setImportStatus] = useState<{
    message: string;
    type: "success" | "error";
  } | null>(null);

  const fetchStreams = useCallback(() => {
    if (!activeOrgId) return;
    setIsLoading(true);
    const status = showArchived ? "" : "?status=active";
    apiClient
      .get(`/api/v1/organizations/${activeOrgId}/revenue_streams${status}`)
      .then((res) => setStreams(res.data.data ?? []))
      .finally(() => setIsLoading(false));
  }, [activeOrgId, showArchived]);

  useEffect(() => {
    fetchStreams();
  }, [fetchStreams]);

  const handleArchive = async (streamId: number) => {
    if (!activeOrgId) return;
    if (!confirm("Archive this revenue stream? Billing records will be retained.")) return;
    setArchivingId(streamId);
    try {
      await apiClient.delete(`/api/v1/organizations/${activeOrgId}/revenue_streams/${streamId}`);
      setStreams((prev) => prev.filter((s) => s.id !== streamId));
    } finally {
      setArchivingId(null);
    }
  };

  const handleImport = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file || !activeOrgId) return;

    const text = await file.text();
    let rows: unknown[];
    try {
      rows = JSON.parse(text);
      if (!Array.isArray(rows)) throw new Error("Expected JSON array");
    } catch (err) {
      setImportStatus({ message: "Invalid JSON file — expected an array of stream objects", type: "error" });
      return;
    }

    try {
      const res = await apiClient.post(
        `/api/v1/organizations/${activeOrgId}/revenue_streams/import`,
        { streams: rows }
      );
      const { created, updated } = res.data.data;
      setImportStatus({
        message: `Import complete: ${created} created, ${updated} updated`,
        type: "success",
      });
      fetchStreams();
    } catch {
      setImportStatus({ message: "Import failed. Check file format.", type: "error" });
    } finally {
      e.target.value = "";
    }
  };

  const activeCount  = streams.filter((s) => s.status === "active").length;
  const primaryCount = streams.filter((s) => s.is_primary).length;

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-semibold text-slate-100 flex items-center gap-2">
            <TrendingUp className="h-6 w-6 text-indigo-400" />
            Revenue Streams
          </h1>
          <p className="text-sm text-slate-400 mt-0.5">
            {activeCount} active stream{activeCount !== 1 ? "s" : ""} ·{" "}
            {primaryCount} primary
          </p>
        </div>
        <div className="flex items-center gap-2">
          <label className="flex items-center gap-1.5 px-3 py-2 bg-slate-800 hover:bg-slate-700 text-slate-300 rounded-lg text-sm cursor-pointer transition-colors">
            <Upload className="h-4 w-4" />
            Import JSON
            <input type="file" accept=".json" className="hidden" onChange={handleImport} />
          </label>
          <button className="flex items-center gap-1.5 px-3 py-2 bg-indigo-600 hover:bg-indigo-500 text-white rounded-lg text-sm font-medium transition-colors">
            <Plus className="h-4 w-4" />
            Add Stream
          </button>
        </div>
      </div>

      {importStatus && (
        <div
          className={`p-3 rounded-lg text-sm ${
            importStatus.type === "success"
              ? "bg-green-900/20 border border-green-800/50 text-green-400"
              : "bg-red-900/20 border border-red-800/50 text-red-400"
          }`}
        >
          {importStatus.message}
        </div>
      )}

      <div className="flex items-center gap-2">
        <button
          onClick={() => setShowArchived(!showArchived)}
          className="flex items-center gap-1.5 text-sm text-slate-400 hover:text-slate-200"
        >
          <ChevronDown
            className={`h-4 w-4 transition-transform ${showArchived ? "rotate-180" : ""}`}
          />
          {showArchived ? "Hide archived" : "Show archived"}
        </button>
      </div>

      <div className="card divide-y divide-slate-800">
        {isLoading ? (
          <div className="py-12 text-center text-slate-500">Loading streams…</div>
        ) : streams.length === 0 ? (
          <div className="py-12 text-center text-slate-500">
            No revenue streams found. Add one to start detecting anomalies.
          </div>
        ) : (
          streams.map((stream) => (
            <div key={stream.id} className="flex items-center justify-between p-4 hover:bg-slate-800/30">
              <div className="flex items-center gap-3">
                <div className={`w-2 h-2 rounded-full flex-shrink-0 ${stream.status === "active" ? "bg-green-400" : "bg-slate-600"}`} />
                <div>
                  <div className="flex items-center gap-2">
                    <span className="text-sm font-medium text-slate-200">{stream.name}</span>
                    {stream.is_primary && (
                      <span className="text-xs bg-indigo-900/40 text-indigo-400 px-1.5 py-0.5 rounded">Primary</span>
                    )}
                    {stream.stream_type && (
                      <span className="text-xs bg-slate-700 text-slate-400 px-1.5 py-0.5 rounded">
                        {STREAM_TYPE_LABELS[stream.stream_type] ?? stream.stream_type}
                      </span>
                    )}
                  </div>
                  <p className="text-xs text-slate-500 mt-0.5">
                    {stream.provider} · {stream.currency}
                    {stream.billing_interval && ` · ${stream.billing_interval}`}
                  </p>
                </div>
              </div>
              {stream.status === "active" && !stream.is_primary && (
                <button
                  onClick={() => handleArchive(stream.id)}
                  disabled={archivingId === stream.id}
                  className="flex items-center gap-1.5 text-xs text-slate-500 hover:text-amber-400 transition-colors disabled:opacity-50"
                >
                  <Archive className="h-3.5 w-3.5" />
                  {archivingId === stream.id ? "Archiving…" : "Archive"}
                </button>
              )}
            </div>
          ))
        )}
      </div>
    </div>
  );
}
