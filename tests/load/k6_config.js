// k6 shared configuration and helpers for RevenueGuard load tests.
// Import this module into individual test scripts.
//
// Usage:
//   import { BASE_URL, authHeaders, randomOrgId, checkResponse } from './k6_config.js';

import { check, sleep } from 'k6';
import http from 'k6/http';
import { Trend, Rate, Counter } from 'k6/metrics';

// -----------------------------------------------
// Target configuration
// -----------------------------------------------

export const BASE_URL = __ENV.BASE_URL || 'https://api.staging.revenueguard.io';

// Test accounts provisioned in staging with representative data:
//   - 3 orgs: small (5k records), medium (200k records), large (2M records)
// JWT tokens are pre-generated and stored in environment variables.
export const TEST_ACCOUNTS = [
  {
    org_id:    __ENV.SMALL_ORG_ID     || '11111111-1111-1111-1111-111111111111',
    token:     __ENV.SMALL_ORG_TOKEN  || 'replace_with_staging_jwt',
    tier:      'small'
  },
  {
    org_id:    __ENV.MEDIUM_ORG_ID    || '22222222-2222-2222-2222-222222222222',
    token:     __ENV.MEDIUM_ORG_TOKEN || 'replace_with_staging_jwt',
    tier:      'medium'
  },
  {
    org_id:    __ENV.LARGE_ORG_ID     || '33333333-3333-3333-3333-333333333333',
    token:     __ENV.LARGE_ORG_TOKEN  || 'replace_with_staging_jwt',
    tier:      'large'
  }
];

// -----------------------------------------------
// Custom metrics
// -----------------------------------------------

export const dashboardLatency    = new Trend('dashboard_latency_ms',     true);
export const anomalyListLatency  = new Trend('anomaly_list_latency_ms',  true);
export const billingListLatency  = new Trend('billing_list_latency_ms',  true);
export const mrrLatency          = new Trend('mrr_latency_ms',           true);
export const errorRate           = new Rate('error_rate');
export const throttleCount       = new Counter('throttle_429_count');
export const cacheHitRate        = new Rate('cache_hit_rate');

// -----------------------------------------------
// Helpers
// -----------------------------------------------

export function authHeaders(token) {
  return {
    'Authorization': `Bearer ${token}`,
    'Content-Type': 'application/json',
    'Accept': 'application/json'
  };
}

export function randomAccount() {
  return TEST_ACCOUNTS[Math.floor(Math.random() * TEST_ACCOUNTS.length)];
}

export function checkResponse(res, name, expectedStatus = 200) {
  const ok = check(res, {
    [`${name}: status ${expectedStatus}`]: (r) => r.status === expectedStatus,
    [`${name}: has data`]:                 (r) => r.json('data') !== undefined,
    [`${name}: response time < 500ms`]:    (r) => r.timings.duration < 500
  });

  errorRate.add(res.status >= 400 && res.status !== 429);

  if (res.status === 429) {
    throttleCount.add(1);
    sleep(1);  // Back off on throttle
  }

  return ok;
}

export function checkCacheHeaders(res) {
  // APIs should not set Cache-Control: no-store on all responses —
  // some responses (dashboard) may be cached by the client for UX.
  // Track whether X-Cache header indicates a Redis cache hit.
  const cacheStatus = res.headers['X-Cache-Status'] || '';
  cacheHitRate.add(cacheStatus === 'HIT');
}

// 30-day date range for billing record queries
export function last30Days() {
  const to   = new Date();
  const from = new Date(to.getTime() - 30 * 24 * 60 * 60 * 1000);
  return {
    from: from.toISOString(),
    to:   to.toISOString()
  };
}
