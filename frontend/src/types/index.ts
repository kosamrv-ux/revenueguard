// =============================================================================
// RevenueGuard — Core TypeScript types
// =============================================================================

// -----------------------------------------------
// Auth
// -----------------------------------------------

export interface AuthUser {
  id: number;
  email: string;
  firstName: string;
  lastName: string;
  fullName: string;
  confirmedAt: string | null;
  orgMemberships: OrgMembership[];
}

export interface OrgMembership {
  orgId: number;
  role: "owner" | "analyst" | "viewer";
}

export interface AuthTokens {
  accessToken: string;
  expiresIn: number;
  user: AuthUser;
}

// -----------------------------------------------
// Organization
// -----------------------------------------------

export type OrgPlan = "starter" | "growth" | "enterprise";
export type OrgStatus = "active" | "suspended" | "churned";

export interface Organization {
  id: number;
  name: string;
  slug: string;
  plan: OrgPlan;
  billingEmail: string;
  stripeCustomerId: string | null;
  chargebeeCustomerId: string | null;
  anomalyThreshold: number;
  timezone: string;
  status: OrgStatus;
  trialEndsAt: string | null;
  createdAt: string;
}

// -----------------------------------------------
// Revenue Streams
// -----------------------------------------------

export type Provider = "stripe" | "chargebee" | "manual";

export interface RevenueStream {
  id: number;
  organizationId: number;
  name: string;
  description: string | null;
  provider: Provider;
  providerProductIds: string[];
  currency: string;
  isPrimary: boolean;
  alertPolicy: Record<string, unknown>;
  status: "active" | "inactive" | "archived";
  createdAt: string;
}

// -----------------------------------------------
// Billing Records
// -----------------------------------------------

export interface BillingRecord {
  id: number;
  externalEventId: string;
  provider: Provider;
  eventType: string;
  amountCents: number;
  amountDollars: number;
  currency: string;
  customerId: string | null;
  subscriptionId: string | null;
  invoiceId: string | null;
  planId: string | null;
  billingPeriodStart: string | null;
  billingPeriodEnd: string | null;
  eventOccurredAt: string;
  revenueStreamId: number | null;
}

// -----------------------------------------------
// Anomaly Detections
// -----------------------------------------------

export type AnomalyType =
  | "revenue_dip"
  | "churn_spike"
  | "billing_failure"
  | "unexpected_surge"
  | "mrr_drop";

export type AnomalySeverity = "critical" | "high" | "medium" | "low";

export interface AnomalyDetection {
  id: number;
  anomalyType: AnomalyType;
  severity: AnomalySeverity;
  zScore: number | null;
  expectedValue: number | null;
  observedValue: number | null;
  deviationPct: number | null;
  deviationDescription: string;
  detectionWindow: string | null;
  detectorVersion: string | null;
  acknowledged: boolean;
  acknowledgedAt: string | null;
  falsePositive: boolean;
  detectedAt: string;
  revenueStreamId: number | null;
  // Detailed view only
  notes?: string | null;
  relatedRecordIds?: number[];
  iqrScore?: number | null;
  acknowledgedBy?: string | null;
  alerts?: AnomalyAlertSummary[];
}

export interface AnomalyAlertSummary {
  id: number;
  channel: string;
  status: string;
}

// -----------------------------------------------
// Alerts
// -----------------------------------------------

export type AlertChannel = "email" | "slack" | "pagerduty";
export type AlertStatus = "pending" | "dispatched" | "failed" | "resolved";

export interface Alert {
  id: number;
  anomalyDetectionId: number | null;
  channel: AlertChannel;
  recipient: string;
  subject: string | null;
  status: AlertStatus;
  dispatchedAt: string | null;
  resolvedAt: string | null;
  correlationId: string;
  retryCount: number;
  createdAt: string;
}

// -----------------------------------------------
// Dashboard
// -----------------------------------------------

export interface MrrMetric {
  current: number;
  previous: number;
  changePct: number;
}

export interface ChurnMetric {
  current: number;
  previous: number;
  trend: "improving" | "worsening" | "stable";
}

export interface RevenueByDay {
  date: string;
  revenueCents: number;
}

export interface ExecutiveDashboard {
  mrr: MrrMetric;
  arr: MrrMetric;
  churnRate: ChurnMetric;
  netRevenueRetention: { current: number; previous: number };
  newRevenueCents: number;
  expansionRevenueCents: number;
  contractionRevenueCents: number;
  churnedRevenueCents: number;
  activeSubscriptions: number;
  anomaliesLast7d: number;
  unresolvedAlerts: number;
  revenueByDay: RevenueByDay[];
}

export interface DashboardMeta {
  period: string;
  dateFrom: string;
  dateTo: string;
  generatedAt: string;
  cachedUntil: string;
}

// -----------------------------------------------
// API Response wrappers
// -----------------------------------------------

export interface ApiResponse<T> {
  data: T;
  meta?: Record<string, unknown>;
}

export interface PaginatedResponse<T> {
  data: T[];
  meta: {
    total: number;
    page: number;
    perPage: number;
    pages: number;
  };
}

export interface ApiError {
  error: {
    code: string;
    message: string;
    details?: Array<{ field: string; message: string }>;
  };
}

// -----------------------------------------------
// Query params
// -----------------------------------------------

export interface BillingRecordFilters {
  provider?: Provider;
  eventType?: string;
  revenueStreamId?: number;
  customerId?: string;
  from?: string;
  to?: string;
  page?: number;
  perPage?: number;
}

export interface AnomalyFilters {
  severity?: string;
  anomalyType?: AnomalyType;
  unacknowledged?: boolean;
  revenueStreamId?: number;
  days?: number;
  page?: number;
  perPage?: number;
}

export type DashboardPeriod = "last_30d" | "last_90d" | "last_12m" | "mtd" | "ytd";
