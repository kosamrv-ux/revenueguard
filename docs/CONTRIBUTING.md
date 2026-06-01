# Contributing to RevenueGuard

Thank you for contributing to RevenueGuard. This guide covers everything you
need to get started: development setup, branch conventions, commit style, pull
request workflow, and our review SLAs.

---

## Table of contents

1. [Development setup](#development-setup)
2. [Branch naming](#branch-naming)
3. [Commit conventions](#commit-conventions)
4. [Pull request checklist](#pull-request-checklist)
5. [Code review guidelines](#code-review-guidelines)
6. [Testing requirements](#testing-requirements)
7. [Security policy](#security-policy)
8. [Review SLAs](#review-slas)

---

## Development setup

### Prerequisites

| Tool        | Version    |
|-------------|------------|
| Ruby        | 3.3.x      |
| Node.js     | 20.x LTS   |
| Python      | 3.11.x     |
| PostgreSQL  | 15.x       |
| ClickHouse  | 24.x       |
| Redis       | 7.x        |
| Docker      | 24.x       |

### Quick start

```bash
# Clone
git clone https://github.com/kosamrv-ux/revenueguard.git
cd revenueguard

# Start backing services
docker compose up -d postgres clickhouse redis kafka

# Backend
cd backend
bundle install
cp .env.example .env.development   # fill in secrets
bundle exec rails db:setup
bundle exec rails s

# Frontend (separate terminal)
cd frontend
npm install
npm run dev

# ML service (optional)
cd ml
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8001
```

### Running tests

```bash
# Backend
cd backend && bundle exec rspec

# Frontend
cd frontend && npm test

# ML
cd ml && pytest
```

### Linting

```bash
cd backend && bundle exec rubocop
cd frontend && npm run lint
cd backend && bundle exec brakeman -q
```

---

## Branch naming

| Type        | Pattern                        | Example                              |
|-------------|--------------------------------|--------------------------------------|
| Feature     | `feat/<short-description>`     | `feat/slack-notifier`                |
| Bug fix     | `fix/<issue-or-description>`   | `fix/timezone-param-500`             |
| Refactor    | `refactor/<area>`              | `refactor/query-optimizer`           |
| Docs        | `docs/<topic>`                 | `docs/api-v2-migration-guide`        |
| Chore       | `chore/<topic>`                | `chore/bump-rack-2.2.9`              |
| Hotfix      | `hotfix/<description>`         | `hotfix/stripe-signature-nil-crash`  |

Branches must be created from `main`. Never commit directly to `main`.

---

## Commit conventions

We follow [Conventional Commits](https://www.conventionalcommits.org/).

```
<type>(<scope>): <short summary>

[optional body]

[optional footer: BREAKING CHANGE: ..., Closes #123]
```

### Types

| Type       | Use for                                      |
|------------|----------------------------------------------|
| `feat`     | New user-visible feature                     |
| `fix`      | Bug fix                                      |
| `perf`     | Performance improvement                      |
| `refactor` | Code restructure (no behavior change)        |
| `test`     | Adding or improving tests                    |
| `docs`     | Documentation only                           |
| `chore`    | Maintenance (deps, CI, tooling)              |
| `infra`    | Infrastructure / Terraform                   |
| `style`    | Formatting (no logic change)                 |

### Scope examples

`api`, `frontend`, `db`, `ml`, `stripe`, `chargebee`, `kafka`, `auth`,
`webhooks`, `multitenancy`, `routes`, `jobs`, `specs`

### Body guidelines

- Explain **why**, not just what.
- Reference production incidents with dates (e.g. "After 2026-05-08 incident…").
- Keep summary line ≤ 72 characters.

---

## Pull request checklist

Before opening a PR, verify:

- [ ] Branch is up-to-date with `main`
- [ ] All existing tests pass (`rspec`, `npm test`, `pytest`)
- [ ] New code has tests (coverage should not decrease)
- [ ] `rubocop` passes with zero offenses
- [ ] `brakeman` reports no new warnings
- [ ] Migration is reversible (or has a documented irreversibility reason)
- [ ] OpenAPI spec updated if API shape changed (`docs/api/openapi.yaml`)
- [ ] CHANGELOG.md `[Unreleased]` section updated
- [ ] PR description explains the **why** and includes a test plan

### PR description template

```markdown
## What and why
<!-- 1–3 sentences. Why is this change needed? -->

## How
<!-- Brief description of the approach. -->

## Test plan
- [ ] Tested locally with <scenario>
- [ ] RSpec / Jest tests added for <case>
- [ ] Regression risk: <none / low / medium — explain>

## Screenshots (if UI change)
```

---

## Code review guidelines

### For authors

- Keep PRs focused: one feature or fix per PR.
- Self-review your diff before requesting review.
- Respond to all comments before marking as resolved.
- Do not merge until all blocking comments are resolved and CI is green.

### For reviewers

- Review for correctness, security, and readability — not style (rubocop handles style).
- Label comments:
  - `nit:` — optional, non-blocking suggestion
  - `blocking:` — must be addressed before merge
  - `question:` — seeking understanding, not requesting change
- Approve when all blocking issues are resolved.

---

## Testing requirements

| Layer      | Framework       | Minimum coverage |
|------------|-----------------|-----------------|
| Backend    | RSpec           | 80% line        |
| Frontend   | Vitest / RTL    | 70% line        |
| ML         | pytest          | 75% line        |

Integration specs (`spec/requests/`) are required for any new API endpoint.
Feature specs for new frontend pages are encouraged but not required.

---

## Security policy

**Do not open public GitHub issues for security vulnerabilities.**

Report security issues to: security@revenueguard.io

Include:
- Description of the vulnerability
- Steps to reproduce
- Affected versions
- Suggested fix (if known)

We aim to respond within 24 hours and patch within 72 hours for critical issues.

---

## Review SLAs

| Priority     | First response | Merge (after approval) |
|--------------|----------------|------------------------|
| Hotfix/P0    | 2 hours        | Same business day      |
| Feature/fix  | 1 business day | 3 business days        |
| Docs/chore   | 2 business days| 5 business days        |

If your PR has not received a review within SLA, ping `#engineering` on Slack
with the PR link.
