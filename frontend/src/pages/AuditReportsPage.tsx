import { useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { format, parseISO } from "date-fns";
import { FileText, Plus, Download, Clock, CheckCircle, XCircle, Loader2 } from "lucide-react";
import { useAuthStore } from "@/hooks/useAuthStore";
import { get, post } from "@/api/client";
import type { PaginatedResponse } from "@/types";

interface AuditReport {
  id: number;
  type: string;
  attributes: {
    reportType: string;
    status: string;
    periodStart: string;
    periodEnd: string;
    totalBilledCents: number | null;
    totalExpectedCents: number | null;
    discrepancyCents: number | null;
    discrepancyPct: number | null;
    findingsCount: number;
    reportUrl: string | null;
    completedAt: string | null;
    createdAt: string;
    requestedBy: string | null;
  };
}

const STATUS_ICONS: Record<string, React.ReactNode> = {
  pending: <Clock className="h-4 w-4 text-yellow-400" />,
  processing: <Loader2 className="h-4 w-4 text-blue-400 animate-spin" />,
  completed: <CheckCircle className="h-4 w-4 text-green-400" />,
  failed: <XCircle className="h-4 w-4 text-red-400" />,
};

const REPORT_TYPE_LABELS: Record<string, string> = {
  billing_accuracy: "Billing Accuracy",
  mrr_reconciliation: "MRR Reconciliation",
  churn_attribution: "Churn Attribution",
};

export default function AuditReportsPage() {
  const activeOrgId = useAuthStore((s) => s.activeOrgId);
  const queryClient = useQueryClient();
  const [showCreateForm, setShowCreateForm] = useState(false);
  const [formData, setFormData] = useState({
    reportType: "billing_accuracy",
    periodStart: "",
    periodEnd: "",
  });

  const { data, isLoading } = useQuery({
    queryKey: ["audit-reports", activeOrgId],
    queryFn: () =>
      get<PaginatedResponse<AuditReport>>(
        `/api/v1/organizations/${activeOrgId}/audit_reports`
      ),
    enabled: !!activeOrgId,
  });

  const createMutation = useMutation({
    mutationFn: () =>
      post(`/api/v1/organizations/${activeOrgId}/audit_reports`, {
        audit_report: {
          report_type: formData.reportType,
          period_start: formData.periodStart,
          period_end: formData.periodEnd,
        },
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["audit-reports", activeOrgId] });
      setShowCreateForm(false);
      setFormData({ reportType: "billing_accuracy", periodStart: "", periodEnd: "" });
    },
  });

  const reports = data?.data ?? [];

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-slate-100">Audit Reports</h1>
          <p className="text-sm text-slate-500 mt-1">
            Billing accuracy and reconciliation reports
          </p>
        </div>
        <button
          onClick={() => setShowCreateForm(true)}
          className="flex items-center gap-2 px-4 py-2 bg-indigo-600 hover:bg-indigo-500 text-white text-sm font-medium rounded-lg transition-colors"
        >
          <Plus className="h-4 w-4" />
          New Report
        </button>
      </div>

      {/* Create form */}
      {showCreateForm && (
        <div className="card">
          <h2 className="text-base font-semibold text-slate-200 mb-4">
            Request New Audit Report
          </h2>
          <div className="grid grid-cols-3 gap-4 mb-4">
            <div>
              <label className="block text-sm text-slate-400 mb-1.5">Report Type</label>
              <select
                value={formData.reportType}
                onChange={(e) => setFormData((prev) => ({ ...prev, reportType: e.target.value }))}
                className="w-full bg-slate-800 border border-slate-700 rounded-lg px-3 py-2 text-slate-200 text-sm"
              >
                <option value="billing_accuracy">Billing Accuracy</option>
                <option value="mrr_reconciliation">MRR Reconciliation</option>
                <option value="churn_attribution">Churn Attribution</option>
              </select>
            </div>
            <div>
              <label className="block text-sm text-slate-400 mb-1.5">Period Start</label>
              <input
                type="date"
                value={formData.periodStart}
                onChange={(e) => setFormData((prev) => ({ ...prev, periodStart: e.target.value }))}
                className="w-full bg-slate-800 border border-slate-700 rounded-lg px-3 py-2 text-slate-200 text-sm"
              />
            </div>
            <div>
              <label className="block text-sm text-slate-400 mb-1.5">Period End</label>
              <input
                type="date"
                value={formData.periodEnd}
                onChange={(e) => setFormData((prev) => ({ ...prev, periodEnd: e.target.value }))}
                className="w-full bg-slate-800 border border-slate-700 rounded-lg px-3 py-2 text-slate-200 text-sm"
              />
            </div>
          </div>
          <div className="flex gap-3">
            <button
              onClick={() => createMutation.mutate()}
              disabled={createMutation.isPending || !formData.periodStart || !formData.periodEnd}
              className="flex items-center gap-2 px-4 py-2 bg-indigo-600 hover:bg-indigo-500 disabled:opacity-50 text-white text-sm rounded-lg"
            >
              {createMutation.isPending && <Loader2 className="h-3 w-3 animate-spin" />}
              Generate Report
            </button>
            <button
              onClick={() => setShowCreateForm(false)}
              className="px-4 py-2 border border-slate-700 text-slate-400 text-sm rounded-lg hover:text-slate-200"
            >
              Cancel
            </button>
          </div>
        </div>
      )}

      {/* Reports table */}
      <div className="card p-0 overflow-hidden">
        <table className="w-full">
          <thead>
            <tr className="border-b border-slate-800">
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">Type</th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">Period</th>
              <th className="text-right text-xs font-medium text-slate-500 px-6 py-3">Discrepancy</th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">Findings</th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">Status</th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">Requested</th>
              <th className="text-right text-xs font-medium text-slate-500 px-6 py-3">Actions</th>
            </tr>
          </thead>
          <tbody>
            {isLoading
              ? Array.from({ length: 3 }).map((_, i) => (
                  <tr key={i} className="border-b border-slate-800/50">
                    <td colSpan={7} className="px-6 py-4">
                      <div className="h-4 bg-slate-800 rounded animate-pulse" />
                    </td>
                  </tr>
                ))
              : reports.map((report) => (
                  <tr key={report.id} className="border-b border-slate-800/50 hover:bg-slate-800/30">
                    <td className="px-6 py-3">
                      <span className="text-sm text-slate-200">
                        {REPORT_TYPE_LABELS[report.attributes.reportType] ?? report.attributes.reportType}
                      </span>
                    </td>
                    <td className="px-6 py-3">
                      <span className="text-sm text-slate-400">
                        {report.attributes.periodStart} — {report.attributes.periodEnd}
                      </span>
                    </td>
                    <td className="px-6 py-3 text-right">
                      {report.attributes.discrepancyPct != null ? (
                        <span className={`text-sm font-medium ${
                          Math.abs(report.attributes.discrepancyPct) > 2
                            ? "text-red-400"
                            : "text-green-400"
                        }`}>
                          {report.attributes.discrepancyPct > 0 ? "+" : ""}
                          {report.attributes.discrepancyPct.toFixed(2)}%
                        </span>
                      ) : (
                        <span className="text-slate-600">—</span>
                      )}
                    </td>
                    <td className="px-6 py-3">
                      <span className="text-sm text-slate-400">
                        {report.attributes.findingsCount}
                      </span>
                    </td>
                    <td className="px-6 py-3">
                      <div className="flex items-center gap-1.5">
                        {STATUS_ICONS[report.attributes.status]}
                        <span className="text-sm text-slate-400 capitalize">
                          {report.attributes.status}
                        </span>
                      </div>
                    </td>
                    <td className="px-6 py-3">
                      <span className="text-sm text-slate-500">
                        {format(parseISO(report.attributes.createdAt), "MMM d")}
                      </span>
                    </td>
                    <td className="px-6 py-3 text-right">
                      {report.attributes.reportUrl && (
                        <a
                          href={report.attributes.reportUrl}
                          className="inline-flex items-center gap-1 text-xs text-indigo-400 hover:text-indigo-300"
                        >
                          <Download className="h-3 w-3" />
                          PDF
                        </a>
                      )}
                    </td>
                  </tr>
                ))}

            {!isLoading && reports.length === 0 && (
              <tr>
                <td colSpan={7} className="px-6 py-12 text-center">
                  <FileText className="h-8 w-8 text-slate-600 mx-auto mb-3" />
                  <p className="text-slate-400">No audit reports yet.</p>
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
