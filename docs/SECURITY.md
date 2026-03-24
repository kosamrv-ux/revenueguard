# Security Controls — RevenueGuard

**Classification**: Internal  
**Last Updated**: March 2026  
**Owner**: Platform Engineering + Security

---

## Overview

This document describes the security controls implemented in RevenueGuard and
their mapping to relevant compliance frameworks (SOC 2 Type II, OWASP Top 10).

---

## Authentication & Session Management

| Control | Implementation |
|---|---|
| Authentication | JWT (HS256), 24h expiry, refresh token pattern |
| Password hashing | bcrypt (cost factor 12) via Devise |
| Session invalidation | JWT secret rotation (all sessions) or per-token blocklist (Redis) |
| MFA | TOTP via Devise-TOTP (Enterprise plan organizations) |
| Brute-force protection | Rack::Attack: 10 sign-in attempts per IP per minute |
| Token storage | `HttpOnly`, `Secure`, `SameSite=Strict` cookies in browser SDK |

---

## Authorization

| Control | Implementation |
|---|---|
| Model | Role-based access control (RBAC): `owner`, `admin`, `analyst`, `viewer` |
| Framework | Pundit (policy objects per resource) |
| Organization isolation | All queries scoped through `Current.organization` |
| Audit | `Pundit::NotAuthorizedError` → 403 + `AuditLogger.log_access_denied` |

---

## Transport Security

| Control | Implementation |
|---|---|
| TLS version | TLS 1.3 minimum (ALB policy `ELBSecurityPolicy-TLS13-1-2-2021-06`) |
| HTTP redirect | ALB listener: HTTP 80 → HTTPS 443 (HTTP 301) |
| HSTS | `max-age=31536000; includeSubDomains; preload` (production) |
| Certificate | ACM-managed, auto-renewed, `api.revenueguard.io` |
| Internal TLS | ElastiCache in-transit encryption enabled |
| Kafka | MSK with TLS broker listeners only |

---

## Rate Limiting

Implemented via Rack::Attack with Redis backing (distributed across ECS tasks).

| Throttle | Limit | Window | Key |
|---|---|---|---|
| Sign-in | 10 req | 60s | Per IP |
| Token refresh | 30 req | 60s | Per IP |
| Password reset | 5 req | 5 min | Per IP |
| Bulk import | 20 req | 60s | Per user |
| Dashboard | 60 req | 60s | Per user |
| API (authenticated) | 300 req | 60s | Per user |
| API (unauthenticated) | 120 req | 60s | Per IP |
| Webhooks | 1,000 req | 60s | Per IP |

All throttle responses include `Retry-After`, `X-RateLimit-Limit`, `X-RateLimit-Remaining`,
and `X-RateLimit-Reset` headers.

---

## Input Validation

| Control | Implementation |
|---|---|
| Parameter stripping | Null bytes, ASCII control chars removed before reaching service layer |
| Enum allowlists | Provider, event_type, severity, sort columns validated against explicit lists |
| Date range bounds | Max 365 days per query (configurable per endpoint; 3 years for audit reports) |
| Pagination bounds | page: 1–10,000; per_page: 1–100 |
| UUID format | Regex validation before database lookup |
| Payload size | `config.middleware.use Rack::ContentLength` + 10 MB limit on all endpoints |
| SQL injection | ActiveRecord parameterized queries only; no string interpolation in WHERE clauses |

**Note**: ClickHouse queries in `ClickhouseAnalytics` use `.to_i` coercion on all
integer parameters. These will be migrated to a proper ClickHouse client with
prepared statements in Q2 2026 (tracked in #infra-571).

---

## Webhook Security

| Control | Implementation |
|---|---|
| Stripe | HMAC-SHA256 via `Stripe-Signature` header; constant-time comparison; 5-min replay window |
| Chargebee | HTTP Basic Auth; constant-time comparison |
| Rejected webhooks | Audit log entry `security.webhook_signature_rejected` with IP and reason |

---

## Data Security

| Control | Implementation |
|---|---|
| Encryption at rest | RDS: KMS-encrypted (alias/revenueguard-rds) |
| Encryption at rest | ElastiCache: at_rest_encryption_enabled |
| Encryption at rest | S3 (ALB logs, exports): SSE-S3 |
| Raw payload purge | `PurgeRawPayloadsJob`: JSONB `raw_payload` column set to NULL after 90 days |
| PII minimization | `customer_id` stored as opaque string; no PII in billing records |
| Audit log retention | 2 years (SOC 2 Type II requirement) |

---

## Security Headers

Applied via Rack middleware before Rails routing:

```
Content-Security-Policy: default-src 'none'; frame-ancestors 'none'; form-action 'none'
Strict-Transport-Security: max-age=31536000; includeSubDomains; preload
X-Content-Type-Options: nosniff
X-Frame-Options: DENY
X-XSS-Protection: 0
Referrer-Policy: strict-origin-when-cross-origin
Permissions-Policy: accelerometer=(), camera=(), geolocation=(), payment=(), usb=()
Cache-Control: no-store
```

---

## Secrets Management

All secrets stored in AWS Secrets Manager.  No secrets in environment variable
plaintext in ECS task definitions — all injected via `secrets:` ARN references.

| Secret | Rotation Period | Method |
|---|---|---|
| `DATABASE_URL` | 90 days | Lambda rotation function (RDS-managed) |
| `JWT_SECRET` | 180 days | Manual; invalidates all sessions |
| `STRIPE_WEBHOOK_SECRET` | On compromise | Stripe Dashboard → Roll signing secret (72h overlap) |
| `CHARGEBEE_API_KEY` | 90 days | Chargebee admin → regenerate (24h overlap) |
| `SLACK_OPS_WEBHOOK_URL` | 365 days | Slack app settings |

---

## Vulnerability Management

- **Dependency scanning**: Bundler-audit and npm audit run in CI on every PR
- **Container scanning**: ECR image scanning enabled on push
- **SAST**: Brakeman (Ruby) and ESLint security plugin (TypeScript) in CI
- **Penetration testing**: Annual third-party pentest (next: October 2026)
- **CVE monitoring**: Snyk SaaS integration, critical CVEs paged to on-call

---

## Incident Response

Security incidents: contact `security@revenueguard.io` or PagerDuty policy `revenueguard-security`.

For suspected data breach:
1. Engage on-call engineer immediately via PagerDuty
2. Isolate affected ECS tasks (`aws ecs update-service --desired-count 0`)
3. Rotate all secrets if compromise scope is unknown
4. Notify VP Engineering and Legal within 1 hour
5. Follow GDPR 72-hour breach notification timeline if EU customer data affected

---

## OWASP Top 10 Mapping (2021)

| OWASP Category | Control |
|---|---|
| A01 Broken Access Control | Pundit RBAC + org isolation |
| A02 Cryptographic Failures | TLS 1.3, KMS at rest, bcrypt passwords |
| A03 Injection | InputSanitization concern, ActiveRecord parameterized queries |
| A04 Insecure Design | Threat modeling in ADR process |
| A05 Security Misconfiguration | Security headers middleware, Brakeman in CI |
| A06 Vulnerable Components | bundler-audit, npm audit, Snyk |
| A07 Auth Failures | Rack::Attack, constant-time comparison, HSTS |
| A08 Software/Data Integrity | Stripe/Chargebee HMAC verification |
| A09 Logging/Monitoring | AuditLogger → CloudWatch → SIEM |
| A10 SSRF | Webhook URLs validated against allowlist (TODO: #sec-214) |
