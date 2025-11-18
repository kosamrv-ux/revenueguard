import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { format, parseISO } from "date-fns";
import { CreditCard, Search, Download } from "lucide-react";
import { billingRecordsApi } from "@/api/endpoints";
import { useAuthStore } from "@/hooks/useAuthStore";
import type { BillingRecordFilters, Provider } from "@/types";

const EVENT_TYPE_COLORS: Record<string, string> = {
  "invoice.paid": "text-green-400",
  "charge.succeeded": "text-green-400",
  "invoice.payment_failed": "text-red-400",
  "charge.failed": "text-red-400",
  "customer.subscription.deleted": "text-orange-400",
  "customer.subscription.created": "text-blue-400",
};

export default function BillingRecordsPage() {
  const activeOrgId = useAuthStore((s) => s.activeOrgId);
  const [filters, setFilters] = useState<BillingRecordFilters>({
    page: 1,
    perPage: 25,
  });
  const [searchCustomerId, setSearchCustomerId] = useState("");

  const effectiveFilters: BillingRecordFilters = {
    ...filters,
    customerId: searchCustomerId.trim() || undefined,
  };

  const { data, isLoading, isError } = useQuery({
    queryKey: ["billing-records", activeOrgId, effectiveFilters],
    queryFn: () => billingRecordsApi.list(activeOrgId!, effectiveFilters),
    enabled: !!activeOrgId,
  });

  const records = data?.data ?? [];
  const meta = data?.meta;

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-slate-100">Billing Records</h1>
          {meta && (
            <p className="text-sm text-slate-500 mt-1">
              {meta.total.toLocaleString()} total billing events
            </p>
          )}
        </div>

        <button className="flex items-center gap-2 px-4 py-2 text-sm border border-slate-700 rounded-lg text-slate-400 hover:text-slate-200 hover:bg-slate-800 transition-colors">
          <Download className="h-4 w-4" />
          Export CSV
        </button>
      </div>

      {/* Filters */}
      <div className="flex items-center gap-3 flex-wrap">
        {/* Customer ID search */}
        <div className="relative">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-slate-500" />
          <input
            type="text"
            placeholder="Search by customer ID..."
            value={searchCustomerId}
            onChange={(e) => {
              setSearchCustomerId(e.target.value);
              setFilters((prev) => ({ ...prev, page: 1 }));
            }}
            className="pl-10 pr-4 py-2 bg-slate-800 border border-slate-700 rounded-lg text-sm text-slate-200 placeholder:text-slate-500 focus:outline-none focus:ring-1 focus:ring-indigo-500 w-64"
          />
        </div>

        {/* Provider filter */}
        <select
          value={filters.provider ?? ""}
          onChange={(e) =>
            setFilters((prev) => ({
              ...prev,
              provider: (e.target.value as Provider) || undefined,
              page: 1,
            }))
          }
          className="bg-slate-800 border border-slate-700 text-slate-300 text-sm rounded-lg px-3 py-2"
        >
          <option value="">All providers</option>
          <option value="stripe">Stripe</option>
          <option value="chargebee">Chargebee</option>
          <option value="manual">Manual</option>
        </select>

        {/* Event type filter */}
        <select
          value={filters.eventType ?? ""}
          onChange={(e) =>
            setFilters((prev) => ({
              ...prev,
              eventType: e.target.value || undefined,
              page: 1,
            }))
          }
          className="bg-slate-800 border border-slate-700 text-slate-300 text-sm rounded-lg px-3 py-2"
        >
          <option value="">All event types</option>
          <option value="invoice.paid">invoice.paid</option>
          <option value="invoice.payment_failed">invoice.payment_failed</option>
          <option value="charge.succeeded">charge.succeeded</option>
          <option value="charge.failed">charge.failed</option>
          <option value="customer.subscription.created">
            subscription.created
          </option>
          <option value="customer.subscription.deleted">
            subscription.deleted
          </option>
        </select>
      </div>

      {isError && (
        <div className="card border-red-800/50 bg-red-900/10">
          <p className="text-red-400 text-sm">
            Failed to load billing records. Please try again.
          </p>
        </div>
      )}

      {/* Table */}
      <div className="card p-0 overflow-hidden">
        <table className="w-full">
          <thead>
            <tr className="border-b border-slate-800">
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Event Type
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Provider
              </th>
              <th className="text-right text-xs font-medium text-slate-500 px-6 py-3">
                Amount
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Customer
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Plan
              </th>
              <th className="text-left text-xs font-medium text-slate-500 px-6 py-3">
                Occurred At
              </th>
            </tr>
          </thead>
          <tbody>
            {isLoading
              ? Array.from({ length: 8 }).map((_, i) => (
                  <tr key={i} className="border-b border-slate-800/50">
                    <td colSpan={6} className="px-6 py-4">
                      <div className="h-4 bg-slate-800 rounded animate-pulse" />
                    </td>
                  </tr>
                ))
              : records.map((record) => (
                  <tr
                    key={record.id}
                    className="border-b border-slate-800/50 hover:bg-slate-800/30 transition-colors"
                  >
                    <td className="px-6 py-3">
                      <span
                        className={`text-sm font-mono ${
                          EVENT_TYPE_COLORS[record.eventType] ?? "text-slate-300"
                        }`}
                      >
                        {record.eventType}
                      </span>
                    </td>
                    <td className="px-6 py-3">
                      <span className="text-xs font-medium px-2 py-0.5 rounded bg-slate-800 text-slate-400 border border-slate-700">
                        {record.provider}
                      </span>
                    </td>
                    <td className="px-6 py-3 text-right">
                      <span className="text-sm font-medium text-slate-200">
                        {record.amountCents > 0
                          ? `$${record.amountDollars.toFixed(2)}`
                          : "—"}
                      </span>
                      {record.currency !== "USD" && (
                        <span className="text-xs text-slate-500 ml-1">
                          {record.currency}
                        </span>
                      )}
                    </td>
                    <td className="px-6 py-3">
                      <span className="text-xs font-mono text-slate-400">
                        {record.customerId ?? "—"}
                      </span>
                    </td>
                    <td className="px-6 py-3">
                      <span className="text-xs text-slate-500">
                        {record.planId ?? "—"}
                      </span>
                    </td>
                    <td className="px-6 py-3">
                      <span className="text-sm text-slate-400">
                        {format(
                          parseISO(record.eventOccurredAt),
                          "MMM d, HH:mm"
                        )}
                      </span>
                    </td>
                  </tr>
                ))}

            {!isLoading && records.length === 0 && (
              <tr>
                <td colSpan={6} className="px-6 py-12 text-center">
                  <CreditCard className="h-8 w-8 text-slate-600 mx-auto mb-3" />
                  <p className="text-slate-400">
                    No billing records found for the current filters.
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
            Page {meta.page} of {meta.pages} · {meta.total.toLocaleString()} total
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
    </div>
  );
}
