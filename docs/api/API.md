# RevenueGuard API Reference

> **Current stable version: v2**  
> v1 is deprecated. Sunset date: **2027-01-01**.  
> Migration guide: [v1-to-v2-migration.md](v1-to-v2-migration.md)  
> Full OpenAPI 3.1 spec: [openapi.yaml](openapi.yaml)

---

## Base URLs

| Environment | Base URL |
|-------------|----------|
| Production  | `https://api.revenueguard.io` |
| Staging     | `https://api.staging.revenueguard.io` |
| Local dev   | `http://localhost:3000` |

---

## Authentication

### JWT (user sessions)

```http
POST /auth/sign_in
Content-Type: application/json

{ "user": { "email": "you@example.com", "password": "..." } }
```

Response:
```json
{ "token": "eyJ...", "user": { "id": 1, "email": "you@example.com" } }
```

Use the token as: `Authorization: Bearer <token>`

Tokens expire after 24 hours. Refresh with `POST /auth/refresh`.

### API Keys (machine-to-machine)

Create keys via the UI or `POST /api/v1/organizations/:org_id/api_keys`.
Use as: `Authorization: Bearer rg_live_<raw_token>`

API keys are SHA-256 digested at rest. The raw token is shown **once** at
creation. Scope keys to minimum required permissions (`read`, `write`, or
`admin`).

### SAML SSO (enterprise)

1. `GET /auth/saml/:org_slug/init` — redirects to your IdP (Okta, Google Workspace)
2. IdP posts `SAMLResponse` to `POST /auth/saml/:org_slug/callback`
3. RevenueGuard validates, JIT-provisions the user if new, and returns a JWT

Configure your IdP with the SP metadata at `GET /auth/saml/:org_slug/metadata`.

---

## Response envelope (v2)

All v2 endpoints return:

```json
{
  "data": <object_or_array>,
  "meta": {
    "api_version": "2",
    "per_page": 25,
    "has_more": true,
    "next_cursor": "eyJk...",
    "total_count": null
  },
  "links": {}
}
```

Errors always return:

```json
{
  "errors": [
    {
      "code": "not_found",
      "title": "Resource not found",
      "detail": "The requested anomaly_detection does not exist."
    }
  ]
}
```

---

## Pagination

All list endpoints use **cursor-based pagination**:

```http
GET /api/v2/organizations/1/anomalies
```

Response includes `meta.next_cursor` (opaque base64 string) and
`meta.has_more`. Pass `?cursor=<next_cursor>` to get the next page.

```http
GET /api/v2/organizations/1/anomalies?cursor=eyJk...
```

When `meta.has_more` is `false`, you have reached the last page.

---

## Rate limiting

| Plan       | Requests / min |
|------------|----------------|
| Starter    | 60             |
| Growth     | 300            |
| Enterprise | 1 000          |

Rate limit headers are returned on every response:

```
X-RateLimit-Limit: 300
X-RateLimit-Remaining: 247
X-RateLimit-Reset: 1749394920
```

On limit exhaustion, the API returns `429 Too Many Requests` with the v2
error envelope.

---

## Endpoints

### Anomalies

#### List anomalies

```http
GET /api/v2/organizations/:org_id/anomalies
```

Query params:

| Param | Type | Description |
|-------|------|-------------|
| `severity` | string | Filter by label: `low`, `medium`, `high`, `critical` |
| `severity_min` | number | Min numeric score (0–100) |
| `stream_id` | integer | Filter to a specific revenue stream |
| `from` | ISO 8601 datetime | Detected at or after |
| `to` | ISO 8601 datetime | Detected at or before |
| `cursor` | string | Pagination cursor |

Response `data` item:

```json
{
  "id": 142,
  "type": "anomaly_detection",
  "severity": "high",
  "severity_score": 87.4,
  "description": "MRR declined 23% below 90-day rolling baseline",
  "detector_version": "2.1.0",
  "detected_at": "2026-04-15T08:33:00Z",
  "acknowledged_at": null,
  "false_positive": false,
  "revenue_stream": {
    "id": 7,
    "name": "Enterprise Monthly",
    "type": "subscription"
  }
}
```

#### Acknowledge anomaly

```http
PATCH /api/v2/organizations/:org_id/anomalies/:id/acknowledge
```

#### Mark as false positive

```http
PATCH /api/v2/organizations/:org_id/anomalies/:id/mark_false_positive
```

---

### Billing records

#### List billing records

```http
GET /api/v2/organizations/:org_id/billing_records
```

Query params: `customer_id`, `currency`, `flagged` (boolean), `from`, `to`, `cursor`.

Response `data` item:

```json
{
  "id": 9823,
  "type": "billing_record",
  "customer_id": "cus_Nzb4...",
  "revenue_stream_id": 7,
  "amount": {
    "cents": 149900,
    "currency": "USD",
    "formatted": "USD 1499.00"
  },
  "billing_period_start": "2026-04-01T00:00:00-05:00",
  "billing_period_end": "2026-04-30T23:59:59-05:00",
  "flagged": false,
  "discrepancy": false,
  "discrepancy_reason": null,
  "source": "stripe",
  "created_at": "2026-04-02T10:11:00Z"
}
```

---

### API keys

#### List API keys

```http
GET /api/v1/organizations/:org_id/api_keys
```

Requires org admin role.

#### Create API key

```http
POST /api/v1/organizations/:org_id/api_keys
Content-Type: application/json

{
  "api_key": {
    "name": "CI/CD pipeline",
    "scopes": ["read", "write"],
    "expires_at": "2027-01-01T00:00:00Z"
  }
}
```

Response includes `raw_token` — store it immediately, it will not be shown again.

#### Revoke API key

```http
DELETE /api/v1/organizations/:org_id/api_keys/:id
```

#### Rotate API key

```http
POST /api/v1/organizations/:org_id/api_keys/:id/rotate
```

Returns a new key with the same metadata. Old key is immediately revoked.

---

### Webhook endpoints

#### List endpoints

```http
GET /api/v1/organizations/:org_id/webhook_endpoints
```

#### Create endpoint

```http
POST /api/v1/organizations/:org_id/webhook_endpoints
Content-Type: application/json

{
  "webhook_endpoint": {
    "url": "https://your-app.example.com/revenueguard-events",
    "event_types": ["anomaly.detected", "alert.created"],
    "description": "Production anomaly feed"
  }
}
```

#### Test delivery

```http
POST /api/v1/organizations/:org_id/webhook_endpoints/:id/test
```

Sends a `ping` event to verify connectivity.

#### Webhook payload format

```json
{
  "id": "evt_abc123",
  "event": "anomaly.detected",
  "created_at": "2026-04-15T08:33:00Z",
  "api_version": "2026-04-28",
  "data": {
    "type": "anomaly_detection",
    "id": 142,
    "severity": "high",
    "severity_score": 87.4
  }
}
```

Payload is signed with HMAC-SHA256. Verify with:

```ruby
expected = OpenSSL::HMAC.hexdigest("SHA256", your_signing_secret, raw_body)
request.headers["X-RevenueGuard-Signature"] == "sha256=#{expected}"
```

---

### Audit logs

```http
GET /api/v1/organizations/:org_id/audit_logs
```

Requires org admin role. Query params: `actor_id`, `resource_type`, `action`,
`from`, `to`, `cursor`.

---

### Alerts

```http
GET  /api/v1/organizations/:org_id/alerts
GET  /api/v1/organizations/:org_id/alerts/:id
POST /api/v1/organizations/:org_id/alerts/:id/resolve
```

---

### Dashboards

```http
GET /api/v1/organizations/:org_id/dashboards/executive
GET /api/v1/organizations/:org_id/dashboards/revenue_waterfall
GET /api/v1/organizations/:org_id/dashboards/cohort_retention
GET /api/v1/organizations/:org_id/dashboards/forecast
GET /api/v1/organizations/:org_id/dashboards/analytics/monthly_revenue
GET /api/v1/organizations/:org_id/dashboards/analytics/anomaly_rate
GET /api/v1/organizations/:org_id/dashboards/analytics/top_streams
GET /api/v1/organizations/:org_id/dashboards/analytics/payment_failure_heatmap
```

All dashboard endpoints accept `?tz=America/Chicago` to control date bucketing.
Use IANA timezone names. Unknown values fall back to the org's configured
timezone then UTC.

---

## Webhook event types

| Event type | Triggered when |
|------------|---------------|
| `anomaly.detected` | New anomaly detection created |
| `anomaly.acknowledged` | Anomaly marked acknowledged |
| `anomaly.false_positive` | Anomaly marked as false positive |
| `alert.created` | New alert raised |
| `alert.resolved` | Alert resolved |
| `billing.reconciliation.completed` | Reconciliation job finished |
| `billing.record.flagged` | Billing record auto-flagged |
| `churn_risk.high` | Org-level churn risk crosses high threshold |
| `revenue_stream.created` | New revenue stream added |
| `revenue_stream.updated` | Revenue stream modified |

---

## Error codes

| Code | HTTP status | Description |
|------|------------|-------------|
| `not_found` | 404 | Resource does not exist or is not accessible |
| `unauthorized` | 401 | Token missing, expired, or invalid |
| `forbidden` | 403 | Insufficient role for this action |
| `validation_error` | 422 | Request body failed validation |
| `rate_limit_exceeded` | 429 | Organization rate limit exceeded |
| `bad_request` | 400 | Malformed request (e.g. missing required param) |
| `internal_error` | 500 | Unexpected server error (tracked in Sentry) |
