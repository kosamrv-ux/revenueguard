/**
 * RevenueGuard — Billing Ingestion Spike Test
 *
 * Simulates a billing event burst typical of month-end subscription renewals
 * where Stripe sends 10,000+ webhook events within a 10-minute window.
 *
 * This test targets the webhook ingestion path (not the API), so it does not
 * use JWT authentication.  Instead it uses pre-signed Stripe-like payloads
 * with a test HMAC secret.
 *
 * Stages:
 *   1. Baseline   ( 10 VU, 2 min)   — Verify webhook endpoint responds correctly
 *   2. Spike      (200 VU, 5 min)   — Month-end burst simulation
 *   3. Sustain    ( 50 VU, 5 min)   — Verify recovery and queue drain
 *   4. Cool-down  (  0 VU, 2 min)
 *
 * SLOs:
 *   - Webhook POST p(95) < 200ms    (fast ingestion, processing is async)
 *   - Webhook POST p(99) < 1,000ms
 *   - error_rate < 0.1%             (webhook drops are data loss)
 *   - All POSTs return 200 or 202
 *
 * Run:
 *   k6 run \
 *     -e BASE_URL=https://api.staging.revenueguard.io \
 *     -e STRIPE_TEST_SECRET=whsec_test_staging \
 *     tests/load/billing_ingestion_spike_test.js
 */

import { check, sleep } from 'k6';
import http              from 'k6/http';
import crypto            from 'k6/crypto';
import { Counter, Rate, Trend } from 'k6/metrics';
import { BASE_URL }     from './k6_config.js';

const WEBHOOK_SECRET  = __ENV.STRIPE_TEST_SECRET || 'whsec_test_staging';
const WEBHOOK_URL     = `${BASE_URL}/webhooks/stripe`;

export const options = {
  stages: [
    { duration: '2m', target: 10  },   // Baseline
    { duration: '5m', target: 200 },   // Spike
    { duration: '5m', target: 50  },   // Sustain
    { duration: '2m', target: 0   }    // Cool-down
  ],

  thresholds: {
    'http_req_duration{endpoint:webhook}': [
      'p(95)<200',
      'p(99)<1000'
    ],
    'webhook_error_rate': ['rate<0.001'],   // < 0.1% errors
    'webhook_accepted':   ['count>1000']    // Sanity: at least 1000 accepted in test run
  }
};

const webhookErrors   = new Rate('webhook_error_rate');
const webhookAccepted = new Counter('webhook_accepted');
const webhookLatency  = new Trend('webhook_latency_ms', true);

const EVENT_TYPES = [
  'invoice.paid',
  'invoice.payment_failed',
  'customer.subscription.created',
  'customer.subscription.deleted',
  'charge.succeeded',
  'charge.failed'
];

export default function () {
  const payload    = generateStripePayload();
  const bodyStr    = JSON.stringify(payload);
  const timestamp  = Math.floor(Date.now() / 1000);
  const signature  = generateStripeSignature(timestamp, bodyStr, WEBHOOK_SECRET);

  const res = http.post(WEBHOOK_URL, bodyStr, {
    headers: {
      'Content-Type':     'application/json',
      'Stripe-Signature': `t=${timestamp},v1=${signature}`
    },
    tags: { endpoint: 'webhook' }
  });

  webhookLatency.add(res.timings.duration);
  webhookErrors.add(res.status >= 500);

  const ok = check(res, {
    'Webhook: 200 or 202':     (r) => r.status === 200 || r.status === 202,
    'Webhook: not 5xx':        (r) => r.status < 500,
    'Webhook: fast response':  (r) => r.timings.duration < 200
  });

  if (ok) webhookAccepted.add(1);

  sleep(0.05 + Math.random() * 0.1);   // 50–150ms between webhooks per VU
}

function generateStripePayload() {
  const eventType = EVENT_TYPES[Math.floor(Math.random() * EVENT_TYPES.length)];
  const customerId = `cus_test_${randomId(8)}`;
  const subId      = `sub_test_${randomId(8)}`;

  return {
    id:         `evt_test_${randomId(16)}`,
    object:     'event',
    type:       eventType,
    created:    Math.floor(Date.now() / 1000),
    livemode:   false,
    data: {
      object: {
        id:             invoiceId(eventType),
        object:         'invoice',
        customer:       customerId,
        subscription:   subId,
        amount_due:     Math.floor(Math.random() * 100000) + 1000,
        currency:       'usd',
        status:         eventType.includes('failed') ? 'open' : 'paid',
        period_start:   Math.floor(Date.now() / 1000) - 2592000,
        period_end:     Math.floor(Date.now() / 1000)
      }
    }
  };
}

function invoiceId(eventType) {
  const prefix = eventType.startsWith('charge') ? 'ch' : 'in';
  return `${prefix}_test_${randomId(12)}`;
}

function generateStripeSignature(timestamp, body, secret) {
  const signedPayload = `${timestamp}.${body}`;
  // k6 crypto module: HMAC-SHA256
  return crypto.hmac('sha256', secret, signedPayload, 'hex');
}

function randomId(length) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  let result  = '';
  for (let i = 0; i < length; i++) {
    result += chars[Math.floor(Math.random() * chars.length)];
  }
  return result;
}
