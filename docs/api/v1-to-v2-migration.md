# Migrating from API v1 to v2

**v1 end-of-life date:** 2027-01-01

This guide covers every breaking change between v1 and v2 and provides
before/after examples for each.

---

## URL prefix

| v1 | v2 |
|---|---|
| `/api/v1/organizations/:id/...` | `/api/v2/organizations/:id/...` |

---

## Response envelope

**v1** returned a flat object or array under a `data` key with no consistent
shape across endpoints:

```json
{ "data": [...] }
// or
{ "data": {...} }
// or (some list endpoints)
[...]
```

**v2** standardises all responses:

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

**Migration:** update your JSON parsing to read `response.data.data` for the
payload and `response.data.meta` for pagination state.

---

## Error responses

**v1** returned errors in several inconsistent shapes depending on the
controller:

```json
{ "error": "Not authorized" }
{ "errors": ["Name can't be blank"] }
{ "message": "Record not found" }
```

**v2** always returns:

```json
{
  "errors": [
    {
      "code": "not_found",
      "title": "Resource not found",
      "detail": "The requested anomaly_detection does not exist.",
      "source": null
    }
  ]
}
```

**Migration:** check `response.data.errors[0].code` instead of checking
for various key names.

---

## Anomaly detections

### Changed fields

| v1 field | v2 field | Notes |
|---|---|---|
| `stream_id` | `revenue_stream.id` | Stream embedded as object |
| `stream_name` | `revenue_stream.name` | — |
| — | `severity_score` | Numeric 0–100 score (new in v2) |
| — | `detector_version` | Version of ML model that fired |

### v1 example

```json
{
  "id": 42,
  "severity": "high",
  "stream_id": 7,
  "stream_name": "Enterprise Monthly",
  "detected_at": "2026-04-01T14:22:00Z"
}
```

### v2 example

```json
{
  "id": 42,
  "type": "anomaly_detection",
  "severity": "high",
  "severity_score": 87.4,
  "detector_version": "2.1.0",
  "detected_at": "2026-04-01T14:22:00Z",
  "acknowledged_at": null,
  "false_positive": false,
  "revenue_stream": {
    "id": 7,
    "name": "Enterprise Monthly",
    "type": "subscription"
  }
}
```

---

## Billing records — amount field

v1 returned a floating-point `amount` which caused rounding issues with some
currencies:

```json
{ "amount": 1234.56, "currency": "USD" }
```

v2 separates cents to avoid float ambiguity:

```json
{
  "amount": {
    "cents": 123456,
    "currency": "USD",
    "formatted": "USD 1234.56"
  }
}
```

**Migration:** divide `amount.cents` by 100 for display. Use `amount.cents`
for arithmetic to avoid floating-point drift.

---

## Billing records — period timezone

v1 returned `billing_period_start` in UTC regardless of organization settings.

v2 returns the period in the organization's preferred timezone (configured in
org settings). The offset is included in the ISO 8601 string:

```
"billing_period_start": "2026-03-01T00:00:00-05:00"   // America/New_York org
```

**Migration:** parse as a full ISO 8601 datetime (most parsers handle the
offset automatically). If you need UTC, convert after parsing.

---

## Pagination

v1 used inconsistent pagination — some endpoints used `page`/`per_page` (offset),
others used `cursor`.

v2 uses cursor-based pagination everywhere:

```
GET /api/v2/organizations/1/anomalies?cursor=<opaque_base64>
```

Cursors are returned in `meta.next_cursor`. When `meta.has_more` is false,
you have reached the end.

**Migration:** remove all `page=N` parameters. Follow `meta.next_cursor` links
until `meta.has_more` is false.

---

## Deprecated v1 endpoints removed in v2

The following v1 endpoints have no v2 equivalent because the functionality
was absorbed into other endpoints:

| Removed endpoint | Replacement |
|---|---|
| `GET /api/v1/.../churn_risk` (collection) | `GET /api/v2/.../anomalies?severity=high` |
| `POST /api/v1/.../billing_records/audit` | `POST /api/v2/.../audit_reports` |

---

## SDK / client library updates

Official client libraries (`revenueguard-ruby`, `revenueguard-node`) will ship
v2-compatible versions by 2026-07-01. Until then, set the base URL to
`/api/v2/` manually and update response parsing per the guide above.

For questions, contact api-support@revenueguard.io or open a ticket in the
developer portal.
