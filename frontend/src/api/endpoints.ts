import { get, post, patch } from "./client";
import type {
  AuthTokens,
  ExecutiveDashboard,
  DashboardMeta,
  AnomalyDetection,
  BillingRecord,
  RevenueStream,
  Alert,
  AnomalyFilters,
  BillingRecordFilters,
  DashboardPeriod,
  PaginatedResponse,
  ApiResponse,
} from "@/types";

// -----------------------------------------------
// Auth
// -----------------------------------------------

export const authApi = {
  signIn: (email: string, password: string): Promise<AuthTokens> =>
    post<AuthTokens>("/auth/sign_in", { user: { email, password } }),

  signOut: (): Promise<void> => post<void>("/auth/sign_out"),

  refresh: (): Promise<{ access_token: string; expires_in: number }> =>
    post("/auth/refresh"),
};

// -----------------------------------------------
// Revenue Streams
// -----------------------------------------------

export const revenueStreamsApi = {
  list: (orgId: number): Promise<ApiResponse<RevenueStream[]>> =>
    get(`/api/v1/organizations/${orgId}/revenue_streams`),

  get: (orgId: number, id: number): Promise<ApiResponse<RevenueStream>> =>
    get(`/api/v1/organizations/${orgId}/revenue_streams/${id}`),

  create: (
    orgId: number,
    data: Partial<RevenueStream>
  ): Promise<ApiResponse<RevenueStream>> =>
    post(`/api/v1/organizations/${orgId}/revenue_streams`, data),

  update: (
    orgId: number,
    id: number,
    data: Partial<RevenueStream>
  ): Promise<ApiResponse<RevenueStream>> =>
    patch(`/api/v1/organizations/${orgId}/revenue_streams/${id}`, data),
};

// -----------------------------------------------
// Billing Records
// -----------------------------------------------

export const billingRecordsApi = {
  list: (
    orgId: number,
    filters?: BillingRecordFilters
  ): Promise<PaginatedResponse<BillingRecord>> =>
    get(`/api/v1/organizations/${orgId}/billing_records`, filters as Record<string, unknown>),

  get: (orgId: number, id: number): Promise<ApiResponse<BillingRecord>> =>
    get(`/api/v1/organizations/${orgId}/billing_records/${id}`),

  requestAudit: (
    orgId: number,
    params: {
      reportType: string;
      periodStart: string;
      periodEnd: string;
      revenueStreamId?: number;
    }
  ) => post(`/api/v1/organizations/${orgId}/billing_records/audit`, { audit: params }),
};

// -----------------------------------------------
// Anomaly Detections
// -----------------------------------------------

export const anomaliesApi = {
  list: (
    orgId: number,
    filters?: AnomalyFilters
  ): Promise<PaginatedResponse<AnomalyDetection>> =>
    get(
      `/api/v1/organizations/${orgId}/anomalies`,
      filters as Record<string, unknown>
    ),

  get: (orgId: number, id: number): Promise<ApiResponse<AnomalyDetection>> =>
    get(`/api/v1/organizations/${orgId}/anomalies/${id}`),

  acknowledge: (
    orgId: number,
    id: number,
    notes?: string
  ): Promise<ApiResponse<AnomalyDetection>> =>
    patch(`/api/v1/organizations/${orgId}/anomalies/${id}/acknowledge`, {
      notes,
    }),

  markFalsePositive: (
    orgId: number,
    id: number,
    notes?: string
  ): Promise<ApiResponse<AnomalyDetection>> =>
    patch(
      `/api/v1/organizations/${orgId}/anomalies/${id}/mark_false_positive`,
      { notes }
    ),
};

// -----------------------------------------------
// Alerts
// -----------------------------------------------

export const alertsApi = {
  list: (orgId: number, page = 1): Promise<PaginatedResponse<Alert>> =>
    get(`/api/v1/organizations/${orgId}/alerts`, { page }),

  resolve: (orgId: number, id: number): Promise<ApiResponse<Alert>> =>
    post(`/api/v1/organizations/${orgId}/alerts/${id}/resolve`),
};

// -----------------------------------------------
// Dashboards
// -----------------------------------------------

export const dashboardsApi = {
  executive: (
    orgId: number,
    period: DashboardPeriod = "last_30d",
    revenueStreamId?: number
  ): Promise<{ data: ExecutiveDashboard; meta: DashboardMeta }> =>
    get(`/api/v1/organizations/${orgId}/dashboards/executive`, {
      period,
      revenue_stream_id: revenueStreamId,
    }),
};
