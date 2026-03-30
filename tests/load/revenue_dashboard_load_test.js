/**
 * RevenueGuard — Revenue Dashboard Load Test
 *
 * Simulates realistic API traffic: dashboard overview, anomaly browsing,
 * billing record pagination, and MRR fetches across mixed org sizes.
 *
 * Scenario stages:
 *   1. Ramp-up    (0→100 VU over 3 min)     — Warm up caches, establish baseline
 *   2. Steady     (100 VU for 10 min)        — Sustained load, measure p95/p99
 *   3. Spike      (100→500 VU over 1 min)    — Simulate end-of-month billing burst
 *   4. Recovery   (500→100 VU over 2 min)    — Verify system stabilizes post-spike
 *   5. Ramp-down  (100→0 VU over 2 min)
 *
 * SLO thresholds (fail the test if not met):
 *   - http_req_duration p(95) < 500ms    (steady state)
 *   - http_req_duration p(99) < 2,000ms  (spike tolerance)
 *   - error_rate < 1%
 *   - throttle_429_count < 50 total
 *
 * Run:
 *   k6 run \
 *     -e BASE_URL=https://api.staging.revenueguard.io \
 *     -e MEDIUM_ORG_TOKEN=<jwt> \
 *     tests/load/revenue_dashboard_load_test.js
 */

import { sleep }   from 'k6';
import http        from 'k6/http';
import {
  BASE_URL,
  authHeaders,
  randomAccount,
  checkResponse,
  checkCacheHeaders,
  dashboardLatency,
  anomalyListLatency,
  billingListLatency,
  mrrLatency,
  last30Days
} from './k6_config.js';

export const options = {
  stages: [
    { duration: '3m',  target: 100 },   // Ramp-up
    { duration: '10m', target: 100 },   // Steady state
    { duration: '1m',  target: 500 },   // Spike
    { duration: '2m',  target: 100 },   // Recovery
    { duration: '2m',  target: 0   }    // Ramp-down
  ],

  thresholds: {
    'http_req_duration{scenario:default}': [
      'p(95)<500',     // SLO: 95th percentile under 500ms
      'p(99)<2000'     // SLO: 99th percentile under 2s even during spike
    ],
    'error_rate':          ['rate<0.01'],   // < 1% errors
    'throttle_429_count':  ['count<50'],    // Minimal throttling in steady state
    'dashboard_latency_ms': ['p(95)<400'],  // Dashboard has its own SLO
    'mrr_latency_ms':       ['p(95)<300']   // MRR endpoint SLO (heavily cached)
  }
};

// -----------------------------------------------
// Main virtual user scenario
// -----------------------------------------------

export default function () {
  const account = randomAccount();
  const headers = authHeaders(account.token);
  const orgId   = account.org_id;
  const dates   = last30Days();

  // 1. Dashboard overview (most common entry point, 40% of requests)
  if (Math.random() < 0.40) {
    const res = http.get(
      `${BASE_URL}/api/v1/organizations/${orgId}/dashboards/overview`,
      { headers, tags: { endpoint: 'dashboard_overview' } }
    );
    dashboardLatency.add(res.timings.duration);
    checkResponse(res, 'Dashboard overview');
    checkCacheHeaders(res);
    sleep(randomThink(1, 3));
  }

  // 2. Anomaly list — first page, unacknowledged filter (30% of requests)
  if (Math.random() < 0.30) {
    const res = http.get(
      `${BASE_URL}/api/v1/organizations/${orgId}/anomalies?unacknowledged=true&per_page=25&severity=high,critical`,
      { headers, tags: { endpoint: 'anomaly_list' } }
    );
    anomalyListLatency.add(res.timings.duration);
    checkResponse(res, 'Anomaly list');
    sleep(randomThink(0.5, 2));

    // 3. Cursor-based pagination — fetch next page (50% of anomaly list visitors)
    if (Math.random() < 0.50 && res.status === 200) {
      const nextCursor = res.json('meta.next_cursor');
      if (nextCursor) {
        const cursorRes = http.get(
          `${BASE_URL}/api/v1/organizations/${orgId}/anomalies?cursor=${nextCursor}&per_page=25`,
          { headers, tags: { endpoint: 'anomaly_cursor_page' } }
        );
        anomalyListLatency.add(cursorRes.timings.duration);
        checkResponse(cursorRes, 'Anomaly cursor page');
      }
    }

    sleep(randomThink(0.5, 1.5));
  }

  // 4. Billing records with date filter (20% of requests)
  if (Math.random() < 0.20) {
    const res = http.get(
      `${BASE_URL}/api/v1/organizations/${orgId}/billing_records` +
      `?from=${dates.from}&to=${dates.to}&per_page=50`,
      { headers, tags: { endpoint: 'billing_list' } }
    );
    billingListLatency.add(res.timings.duration);
    checkResponse(res, 'Billing records');
    sleep(randomThink(1, 4));
  }

  // 5. Churn risk endpoint (10% of requests)
  if (Math.random() < 0.10) {
    const res = http.get(
      `${BASE_URL}/api/v1/organizations/${orgId}/churn_risks`,
      { headers, tags: { endpoint: 'churn_risk' } }
    );
    mrrLatency.add(res.timings.duration);
    checkResponse(res, 'Churn risk');
    sleep(randomThink(0.5, 2));
  }

  sleep(randomThink(0.2, 1));
}

function randomThink(min, max) {
  return min + Math.random() * (max - min);
}
