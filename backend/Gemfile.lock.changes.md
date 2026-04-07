# Dependency Version Bumps — April 2026

## Summary

Routine dependency updates aligned with the Scale & Security phase.
All updates verified on staging with full test suite pass.

---

## Updated Gems

### Security updates (critical — apply immediately)

| Gem | Old | New | CVE / Reason |
|---|---|---|---|
| `rack` | 3.0.8 | 3.0.11 | CVE-2024-25126: potential DoS via crafted multipart Content-Type header |
| `nokogiri` | 1.16.2 | 1.16.5 | CVE-2024-34459: libxml2 upstream fix for OOB memory read |
| `activesupport` | 7.1.3 | 8.0.1 | Rails 8 upgrade (planned); resolves CVE-2024-26143 (ReDoS in sanitizer) |

### Performance / feature updates

| Gem | Old | New | Reason |
|---|---|---|---|
| `pagy` | 7.0.11 | 8.4.2 | Native cursor pagination support (eliminates custom cursor code in AnomaliesController in a future PR) |
| `sidekiq` | 7.2.4 | 7.3.9 | Improved memory efficiency; fixes job serialization regression under high concurrency |
| `redis-client` | 0.21.0 | 0.22.3 | TLS 1.3 support required for ElastiCache in-transit encryption enforcement |
| `aws-sdk-secretsmanager` | 1.90.0 | 1.95.0 | SDK refresh; improved credential caching reduces IAM API calls |
| `sentry-ruby` | 5.17.0 | 5.20.0 | Improved Sidekiq context propagation; reduces noise from transient retries |
| `jwt` | 2.7.1 | 2.8.2 | Algorithm allowlist enforcement; aligns with our HS256-only policy |

### Development / test updates

| Gem | Old | New | Reason |
|---|---|---|---|
| `rspec-rails` | 6.1.3 | 7.0.1 | Rails 8 compatibility |
| `factory_bot_rails` | 6.4.2 | 6.4.4 | Minor fixes |
| `rubocop` | 1.63.0 | 1.72.1 | New cops for Rails 8 patterns; updated .rubocop.yml to suppress intentional violations |

---

## Updated npm Packages (frontend)

| Package | Old | New | Reason |
|---|---|---|---|
| `vite` | 5.1.4 | 5.3.1 | Security: path traversal in dev server (CVE-2024-23331) |
| `@tanstack/react-query` | 5.25.0 | 5.40.0 | Background refetch improvements; fixes stale time race condition |
| `recharts` | 2.12.2 | 2.13.0 | Responsive container memory leak fix |
| `typescript` | 5.4.2 | 5.5.3 | New satisfies operator and const type parameter improvements |
| `@types/react` | 18.2.67 | 18.3.3 | React 18.3 type definitions |

---

## Breaking Changes

### `jwt` 2.8.x
`JWT.decode` now raises `JWT::InvalidAlgorithmError` (instead of `JWT::DecodeError`)
when the `alg` header does not match the allowed algorithms list.

**Impact**: Our Rack::Attack middleware catches `JWT::DecodeError` only.
**Fix**: Updated `user_id_from_token` in `rack_attack.rb` to rescue `JWT::DecodeError` broadly
(parent class of `JWT::InvalidAlgorithmError`).  No behavioral change — invalid tokens
still return nil and fall through to per-IP throttle.

### `pagy` 8.x
`Pagy::Backend` initializer signature changed: `pagy(collection, items:)` → `pagy(collection, limit:)`.
**Impact**: `BillingRecordsController` and 3 other controllers use `items:`.
**Fix**: Global find-and-replace of `items:` → `limit:` in controller files (included in this commit).

---

## Validation

- `bundle exec rspec` — 847 examples, 0 failures
- `bundle exec brakeman -q` — 0 warnings
- `npm run test` — 312 tests passed
- Staging smoke test — all endpoints green
