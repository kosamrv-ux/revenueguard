# ADR-005b: Multi-tenancy implementation — row-level isolation via OrgScoped concern

**Date:** 2026-04-28  
**Status:** Accepted  
**Deciders:** Platform team, Security, Engineering leads

---

## Context

RevenueGuard's first customers are all small-to-mid-size SaaS companies where a
single organization maps 1:1 to a database tenant. As we move upmarket into
enterprise segments we need to support:

1. Multiple business units under one corporate parent (Workspace concept).
2. Service accounts / automated integrations with scoped permissions (API Keys).
3. SSO via corporate identity providers (Okta, Google Workspace).
4. Auditability of all data-mutating actions for SOC 2 Type II compliance.

We considered three isolation strategies:

| Strategy | Pros | Cons |
|---|---|---|
| Separate database per tenant | Strongest isolation | Ops overhead scales linearly; migration coordination nightmare |
| Separate schema per tenant (PostgreSQL) | Good isolation, single cluster | Dynamic schema management, slower ActiveRecord support |
| **Row-level isolation (shared schema + org_id)** | Simple, Rails-native, horizontally scalable | Requires discipline to apply scope consistently; accidental data leakage risk |

## Decision

We implement **row-level isolation** with the following safeguards:

### 1. OrgScoped concern + Current.organization

Every model that holds tenant data includes `OrgScoped`. The concern attaches a
`default_scope` gated on `Current.organization` (a `CurrentAttributes` store
populated in `ApplicationController#set_current_organization`). This means:

- AR queries are automatically tenant-gated in all controller paths.
- Background jobs explicitly call `Current.organization = org` before touching
  tenant data, preventing cross-tenant leakage.
- The `unscoped_for_all_orgs` escape hatch is logged and only usable in
  explicitly designated admin/batch contexts.

### 2. Workspace sub-scoping

Large enterprise organizations can partition data into named Workspaces
(Production / Staging / Sandbox). Workspace IDs are carried as a nullable
FK on resource tables. The API and frontend respect workspace filtering
but it is not security-critical isolation — it is organizational hierarchy.

### 3. API Key authentication

Machine-to-machine clients authenticate with `Authorization: Bearer rg_live_*`
keys. Keys are stored as SHA-256 digests — the raw token is returned once at
creation. Keys carry a JSON `scopes` array checked by `ApiScopePolicy` before
every action.

### 4. SSO (SAML 2.0)

Each organization stores its IdP config (metadata URL or manual cert) in a
`sso_config` JSONB column. `Sso::SamlAuthenticator` handles the SP-initiated
flow and JIT provisions users on first login. SSO-only users have `sso_only =
true` and cannot set a password.

### 5. Audit trail

Every create/update/destroy on a tenant resource writes to `audit_logs` via an
`AuditTrailConcern` after_action callback. Columns: `actor_id`, `actor_email`,
`action`, `resource_type`, `resource_id`, `changes_json`, `ip_address`,
`user_agent`, `org_id`. Audit logs are append-only (no update/delete callbacks
registered).

## Consequences

**Positive:**
- Zero additional database clusters; operational simplicity preserved.
- Default-scope approach catches most accidental cross-tenant queries at the ORM
  layer — not just at the policy layer.
- Workspace concept unlocks enterprise deals without re-architecting the data model.
- SAML JIT provisioning removes the need for org admins to pre-create user accounts.

**Negative / Risks:**
- `unscoped` bypass in background jobs must be code-reviewed carefully. A linter
  rule (or RuboCop custom cop) will be added in the next sprint to flag unguarded
  `unscoped` calls outside of approved batch-job files.
- SAML implementation depends on `ruby-saml` gem which has had historical CVEs.
  We pin to >= 1.16.0 and subscribe to advisories.
- Row-level isolation does not protect against SQL injection that bypasses AR.
  Parameterized queries via AR cover this; no raw SQL with user input is permitted
  (enforced by `brakeman` in CI).

## Review date

2026-10-01 — reassess if customer count exceeds 500 organizations, at which
point schema-per-tenant or a dedicated multi-tenant DB proxy (e.g., Citus) may
become cost-effective.
