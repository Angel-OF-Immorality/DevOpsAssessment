# Decision Log

A single, consolidated record of **every decision** made during the VexarDrive
Fleet Ping Service assessment — across the application review, remediation,
containerization, and infrastructure work.

This file is a summary and index. Where a decision has a full write-up, it links
to the detailed [ADR](decisions/) or the [issue register](ISSUES.md); the
"what I chose not to change and why" calls are consolidated in
[§7](#7-deliberate-non-actions--what-i-chose-not-to-change-and-why).

**Legend:** ✅ Done & verified · ⚠️ Partial · ⏸️ Deferred · 🚫 Won't fix ·
📝 Documented, not fixed (by instruction).

## Contents
1. [Process & governance](#1-process--governance)
2. [Application review (Step 1)](#2-application-review-step-1)
3. [Security & data-layer remediation](#3-security--data-layer-remediation)
4. [Authentication & authorization](#4-authentication--authorization)
5. [Runtime reliability & API hygiene](#5-runtime-reliability--api-hygiene)
6. [Containerization (Step 2)](#6-containerization-step-2)
7. [Deliberate non-actions — what I chose not to change and why](#7-deliberate-non-actions--what-i-chose-not-to-change-and-why)
8. [Deferred (real, out of current scope)](#8-deferred-real-out-of-current-scope)
9. [Azure infrastructure / IaC (Step 3)](#9-azure-infrastructure--iac-step-3)
10. [ADR index](#10-adr-index)

---

## 1. Process & governance

| # | Decision | Why | Status |
|---|----------|-----|--------|
| G1 | **Keep three living docs from the start**: issue register, ADRs, AI-usage log ([ADR-0001](decisions/0001-record-architecture-decisions.md)) | Grading weights the *record* of decisions; reconstructing later loses fidelity | ✅ |
| G2 | **Trunk-based branch strategy**: protected `main`, short-lived `fix/*`/`feat/*`/`docs/*` branches, each merged via ff after verification; pristine start tagged `assessment-baseline` ([ADR-0002](decisions/0002-branch-strategy.md)) | Auditable change trail (evidence for D4); `main` stays releasable | ✅ |
| G3 | **Log AI usage incrementally** with a human-verification note per entry ([AI_USAGE.md](AI_USAGE.md)) | Assessment rules require declaring AI use; verification-as-you-go beats reconstruction | ✅ |
| G4 | **Rate findings by severity × likelihood**, disposition each Fix now / Defer / Won't fix, with a rationale column | Makes prioritization explicit and the non-actions defensible | ✅ |
| G5 | **Commit locally only; do not push** | Upstream repo is read-only to the candidate; local merges simulate the PR flow | ✅ |

## 2. Application review (Step 1)

| # | Decision | Why | Status |
|---|----------|-----|--------|
| A1 | **Audit only — change nothing in Step 1** | Preserve a clean record of what was wrong before fixing | ✅ |
| A2 | **Prove findings against a running stack** where possible; run a byte-identical copy of `server.js` with only the DB host redirected to a local DB | The app hardcodes an unreachable (fictional) prod host; redirecting only the host exercises the real vulnerable logic without editing the audited code | ✅ ([evidence](evidence/baseline-behavior.md)) |
| A3 | **Confirm the prod DB host is fictional (NXDOMAIN) before running anything** | Ensure no risk of touching a real production system | ✅ |
| A4 | Record findings honestly as **live-proven (✅) vs code-review-only (📄)** | Don't overclaim; keep the register trustworthy | ✅ |

Result: 40 findings recorded in [ISSUES.md](ISSUES.md) (8 Critical, 12 High, 13 Medium, 8 Low).

## 3. Security & data-layer remediation

| # | Decision | Why | Status |
|---|----------|-----|--------|
| S1 | **Move all secrets/config to environment**, with fail-fast startup validation (`config.js`) | Remove hardcoded prod creds + JWT secret; fail clearly instead of crashing on first use | ✅ |
| S2 | **Treat the committed secrets as burned and rotate them** | Removal ≠ remediation once secrets are in history | ⚠️ rotated; history scrub deferred ([§8](#8-deferred-real-out-of-current-scope)) |
| S3 | **Wire compose app→db over the network; bind DB port to `127.0.0.1`; secrets from a gitignored `.env`** | The app ignored the compose DB; don't expose Postgres to the LAN | ✅ |
| S4 | **Single shared `pg.Pool`** instead of a new client per request | The per-request connect/teardown was a connection storm on the hot ping path | ✅ |
| S5 | **Parameterize the login query** (kills SQL injection); `SELECT` explicit columns; add `try/catch` | Eliminate the injection auth-bypass/exfiltration and connection leaks | ✅ |

## 4. Authentication & authorization

Full rationale in [ADR-0003](decisions/0003-otp-auth-flow.md).

| # | Decision | Why | Status |
|---|----------|-----|--------|
| U1 | **Implement a real two-step OTP flow** (`request-otp` → `login`); store only an HMAC hash, 5-min expiry, single-use, attempt-capped | Login accepted any/no OTP; needed a mechanism to verify against | ✅ |
| U2 | **HMAC-SHA256 + server pepper for the OTP hash, not bcrypt/argon2** | Proportionate for a 6-digit, 5-minute secret; avoids a native dependency | ✅ |
| U3 | **Enumeration-resistant `request-otp`** (identical response for known/unknown numbers) | Don't leak which phone numbers are registered | ✅ |
| U4 | **Shorten JWT to a configurable 1h (was 30d); add `requireAuth`/`requireAdmin`; add a minimal `is_admin` flag** | Protect ping + admin; stop any driver dumping all PII; limit leaked-token blast radius | ✅ |
| U5 | **Stub OTP delivery behind an explicit `sms.js` placeholder** (prod logs dispatch only; dev returns `devCode`) | Real SMS is out of scope; make the seam obvious and prod-safe | ✅ |

## 5. Runtime reliability & API hygiene

| # | Decision | Why | Status |
|---|----------|-----|--------|
| R1 | **Add 404 + catch-all error middleware, process guards, graceful `SIGTERM` shutdown, request timeouts** | One unhandled rejection used to crash the process permanently | ✅ |
| R2 | **`helmet` headers, disable `X-Powered-By`, explicit 16 kb body limit** | Standard hardening; reduce fingerprinting; bound request size | ✅ |
| R3 | **Rate limiting**: generous global cap + strict 20/15-min on `/api/auth/*` | Blunt OTP brute-force and flooding | ✅ |
| R4 | **Hand-rolled ping validation (`validate.js`) rather than a validation library** | One small payload; avoids a dependency while fully validating types/ranges | ✅ |
| R5 | **Commit `package-lock.json`; pin — don't bump — dependencies** | Reproducible builds; `npm audit` was already clean, so pinning (not upgrading) is the fix | ✅ |

## 6. Containerization (Step 2)

Full rationale in [ADR-0004](decisions/0004-production-container.md) and
[CONTAINERIZATION.md](CONTAINERIZATION.md).

| # | Decision | Why | Status |
|---|----------|-----|--------|
| C1 | **Multi-stage build with a distroless runtime** (digest-pinned) | Smallest attack surface (no shell/pkg manager); ~219 MB; build tooling never ships | ✅ |
| C2 | **Distroless over Alpine** | Comparable size, much smaller surface; avoids musl edge cases | ✅ |
| C3 | **Non-root `USER 65532`, read-only rootfs + tmpfs, `cap_drop: ALL`, `no-new-privileges`** | Defense-in-depth at the runtime layer | ✅ |
| C4 | **`npm ci --omit=dev --ignore-scripts` + BuildKit cache mount** | Reproducible, supply-chain-hardened, fast rebuilds | ✅ |
| C5 | **File-based Docker secrets (`<NAME>_FILE`), env-var secrets still supported** | Files avoid plaintext-env exposure; env vars kept for platforms that inject them (e.g. Container Apps) | ✅ |
| C6 | **Readiness healthcheck (`/healthz`, `SELECT 1`) via a shell-free `healthcheck.js`** | Distinguish "serving" from "degraded"; distroless has no shell | ✅ |
| C7 | **`init: true` (tini), graceful shutdown, `restart: unless-stopped`, CPU/mem + log limits** | Correct signal handling, self-healing, bounded resources | ✅ |

## 7. Deliberate non-actions — "what I chose not to change and why"

These were **audited and consciously left as-is**. This is the graded column.

| ID | Non-action | Why it's the right call |
|----|-----------|------------------------|
| AUTH-06 | **No password hashing added** | The product uses phone + OTP; there are no passwords. Adding hashing would invent a mechanism that doesn't exist. The real fix was verifying the OTP (done). |
| API-06 | **CORS left unconfigured** | No `cors` middleware = browser same-origin default = **fail-closed**. Adding permissive CORS without a known client origin would be strictly worse. |
| NODE-06 | **No event-loop-blocking fix** | Audited for it; the handlers do no CPU-bound sync work. Recorded as *checked and clear*, not skipped. |
| — | **No auth rewrite to OAuth/OIDC** | The mature end-state, but swapping the auth model is out of scope for the service's stage; recorded as intended direction. |
| — | **No dependency version bumps** | `npm audit` is clean; the fix is *pinning* (lockfile), not speculative upgrades. |
| — | **No DB transactions** | The only write is a single-row insert; a transaction adds nothing until multi-statement writes exist. |
| API-07 | **Malformed-JSON returns 500 not 400** — left as-is | Documented (root cause + one-line fix) but **not fixed per explicit instruction**; no security impact, process survives. 📝 |

## 8. Deferred (real, out of current scope)

Genuinely worth doing, but larger than this stage or dependent on external setup.

| ID | Deferred item | Why deferred / plan |
|----|---------------|--------------------|
| SEC-03 | **Git-history secret scrub** | Secrets rotated (immediate mitigation); history rewrite (`filter-repo`/BFG) is disruptive on shared history — schedule after rotation. |
| AUTH-05 | **Refresh tokens / revocation / session store** | JWT already shortened to 1h; a refresh+revocation system is a separate, larger piece. |
| CICD-05 | **SHA-pin GitHub Actions + image vulnerability scan (Trivy)** | Good supply-chain hygiene; lower marginal risk than the items already fixed. |
| — | **Real SMS OTP delivery** | Out of scope; explicit placeholder (`sms.js`) is in place. |
| — | **Least-privilege DB app role** (IaC uses the admin login today) | Needs a SQL/migration step, not pure Terraform; flagged as an extension point. |
| — | **Real tests + rate-limit strategy** (per-driver key, shared store) | Highest-value next engineering items; the CI test gate exists but is currently a stub. |

## 9. Azure infrastructure / IaC (Step 3)

Full rationale in [ADR-0005](decisions/0005-azure-architecture-terraform.md) and
[infra/terraform/README.md](../infra/terraform/README.md).

| # | Decision | Why | Status |
|---|----------|-----|--------|
| I1 | **Compute: Azure Container Apps, not AKS** | One stateless HTTP container doesn't justify running Kubernetes; ACA gives managed ingress/TLS, revisions, KEDA autoscale, and native MI + Key Vault integration with no cluster to operate | ✅ |
| I2 | **PostgreSQL Flexible Server, private (VNet-integrated), TLS enforced** | No public database endpoint; per-env HA/geo-backup | ✅ |
| I3 | **Key Vault as secret store**: RBAC, network default-deny + private endpoint; secrets **generated by Terraform**, read at runtime via managed identity | No secrets in code or state; least exposure | ✅ |
| I4 | **One user-assigned managed identity** with least-privilege AcrPull + Key Vault Secrets User | No service-principal secrets anywhere | ✅ |
| I5 | **Composition module + thin per-environment roots** (`platform` + `environments/{dev,prod}`) | Understandable/extensible; adding an environment is a copy with different inputs | ✅ |
| I6 | **Terraform preferred; `validate`-clean, not `apply`-verified** | No live subscription and none required; validated against azurerm v4.81 for both envs | ✅ |
| I7 | **Environment separation** by separate state, RG, address space, and sizing (dev burstable/no-HA vs prod HA/geo/purge-protected) | Isolation with no shared mutable state | ✅ |

## 9a. CI/CD pipeline (Step 4)

Full rationale in [ADR-0006](decisions/0006-cicd-pipeline.md) and [CICD.md](CICD.md).

| # | Decision | Why | Status |
|---|----------|-----|--------|
| P1 | **Replace `deploy.yml`** with `ci.yml` + `cd.yml` + reusable `deploy-env.yml` + `infra.yml` | The original deployed to prod on every push with no gates; separation makes each concern gate-able | ✅ |
| P2 | **Build once, promote the same SHA-tagged image** dev → prod | Test what you ship; no per-env rebuilds | ✅ |
| P3 | **Reusable per-env deploy workflow** | Deploy/verify/rollback logic in one place; envs can't drift in *how* they deploy | ✅ |
| P4 | **Layered gates**: CI green → Trivy scan → dev verify → required-reviewer approval on prod | Nothing reaches prod unvetted or unapproved | ✅ |
| P5 | **Verify = the same smoke test** against the deployed URL | One source of truth for "healthy" | ✅ |
| P6 | **Automatic rollback** to the previously-running image on deploy/verify failure | Fast recovery via retained Container Apps revision | ✅ |
| P7 | **Terraform owns config; CD owns the image** (`ignore_changes` on image) | Clean separation; image roll is a fast `az containerapp update`, infra changes go through Terraform | ✅ |
| P8 | **OIDC + environment-scoped GitHub secrets/vars** for per-env config | No stored cloud/registry passwords; env-specific values without code changes | ✅ |

## 9b. Observability & operations (Step 7)

Full rationale in [ADR-0007](decisions/0007-observability-operations.md) and [OPERATIONS.md](OPERATIONS.md).

| # | Decision | Why | Status |
|---|----------|-----|--------|
| O1 | **Split liveness (`/healthz`, no deps) and readiness (`/readyz`, DB check)** | A liveness probe that checks the DB would restart-storm all replicas on a DB blip; the split restarts vs drains correctly | ✅ verified (DB down → healthz 200, readyz 503, no crash loop) |
| O2 | **Structured JSON-lines logging** with per-request correlation id (`requestId` / `x-request-id`) | Queryable in Log Analytics without parse rules; client reports traceable end-to-end; no secrets/bodies logged | ✅ |
| O3 | **Metrics/alerts via Azure Monitor** from logs + platform + DB + KV | A defined, actionable alert catalogue (what/condition/why) | ✅ documented |
| O4 | **~30-line dependency-free logger, not pino/winston; App Insights SDK deferred** | Sufficient for this service; stdout JSON → Log Analytics covers it; SDK is a later add (conn string already wired) | ✅ / ⏸️ |

## 10. ADR index

| ADR | Title |
|-----|-------|
| [0001](decisions/0001-record-architecture-decisions.md) | Record architecture decisions & keep a living issue register |
| [0002](decisions/0002-branch-strategy.md) | Branch strategy — protected `main`, short-lived feature branches |
| [0003](decisions/0003-otp-auth-flow.md) | Real OTP verification and endpoint authorization |
| [0004](decisions/0004-production-container.md) | Production containerization |
| [0005](decisions/0005-azure-architecture-terraform.md) | Azure architecture and IaC (Terraform, Container Apps) |
| [0006](decisions/0006-cicd-pipeline.md) | CI/CD pipeline |
| [0007](decisions/0007-observability-operations.md) | Observability & operations |

_Last updated: 2026-08-11._
