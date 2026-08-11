# AI Usage Declaration

The assessment rules require declaring the use of AI assistance. This file is
maintained **as work happens**, not reconstructed at the end.

## Summary

| Field | Value |
| ----- | ----- |
| AI tool | Claude Code (Anthropic), model Claude Sonnet/Opus |
| Mode of use | Pair-programming assistant: audit, code, docs, tooling |
| Human oversight | All findings verified against a running stack; all changes reviewed before commit |
| What AI did NOT do | No secrets invented; no destructive DB actions; no changes committed without human-visible diffs |

## How to read this log

Each entry: what was asked, what the AI did, and how the output was **verified by a
human** (not taken on faith). Verification is the important column — AI output is
treated as a draft until proven against the running system.

## Log

### 2026-08-11 — Environment bring-up
- **Asked:** Clone repo, get it running with `docker compose up`, hit every endpoint.
- **AI did:** Cloned repo; found no container runtime installed; installed Docker;
  ran `docker compose up --build`; seeded the local Postgres; curled all endpoints.
- **Verified:** Human observed real HTTP responses and container logs (captured in
  `docs/evidence/baseline-behavior.md`). Confirmed the hardcoded DB host is a
  **fictional** host (`NXDOMAIN`) before running anything, so no real production
  system could be touched.

### 2026-08-11 — Baseline behavior confirmation (no changes)
- **Asked:** Confirm baseline behavior before changing anything.
- **AI did:** Captured status codes / bodies for all four endpoints. To exercise
  application logic against a real DB (the app ignores the compose DB and points at
  an unreachable prod host), ran an **isolated copy** of `server.js` with only the
  DB host redirected — vulnerable logic left byte-identical. Proved: OTP never
  verified, SQL injection auth bypass, unauthenticated admin PII dump, JWT 30-day
  HS256 with hardcoded secret, process crash on unhandled rejection.
- **Verified:** Every claim backed by a captured request/response in
  `docs/evidence/baseline-behavior.md`. No repo files were modified to do this.

### 2026-08-11 — Living docs scaffolding
- **Asked:** Create `docs/ISSUES.md`, `docs/decisions/` (ADRs), `docs/AI_USAGE.md`.
- **AI did:** Created this file, the issue register, ADR directory + first ADRs.
- **Verified:** Human reviews the content of each file before commit.

### 2026-08-11 — Branch strategy
- **Asked:** Create a branch strategy (main protected, feature branches) as D4 evidence.
- **AI did:** Tagged the pristine starting commit as `assessment-baseline`; created
  feature branch `docs/audit-baseline`; documented the strategy in
  [ADR-0002](decisions/0002-branch-strategy.md).
- **Verified:** `git branch` / `git tag` output confirms structure.

### 2026-08-11 — Step 1 Application Review (audit only, no fixes)
- **Asked:** Pure audit pass across auth, secrets/config, data layer, Node runtime
  risks, API hygiene, dependencies, deployment. Record each finding with
  severity × likelihood and a Fix now / Defer / Won't fix decision.
- **AI did:** Read all source; cross-checked each theoretical issue against the
  running stack where possible; wrote findings into `docs/ISSUES.md` with an
  explicit "what I chose not to change and why" column. No source files fixed.
- **Verified:** Findings with a live proof link back to `docs/evidence/`. Findings
  that are code-review-only (no runtime proof) are marked as such honestly.

### 2026-08-11 — Step 2 remediation: `fix/secrets-and-config`
- **Asked:** Start fixing the findings (priority order).
- **AI did:** Added `config.js` (env-driven config + fail-fast validation of required
  vars), `.env.example`, `.gitignore`, `.dockerignore`. Removed hardcoded DB creds,
  JWT secret, and prod host from `server.js`. Rewired `docker-compose.yml` so the app
  reaches the `db` service over the compose network, with secrets interpolated from a
  gitignored `.env`, the DB port bound to `127.0.0.1` only, and a db healthcheck +
  `depends_on: service_healthy`. Generated **rotated** local-only secrets (the
  committed `V3xar@2024!Prod` / `vexar-super-secret-key-2024` are treated as burned).
  Fixes SEC-01/02/04/05/06 and DOCK-06; SEC-03 rotation done for local, history-scrub
  still deferred.
- **Verified (human-visible):** `docker compose up` brings the app up healthy against
  the local DB; `POST /api/fleet/ping` now returns `{"status":"ok"}` and the row lands
  in Postgres (previously 500 / crash against the fake prod host). Missing-var startup
  fails fast naming the exact vars. `grep` confirms no hardcoded secrets remain in
  tracked source. Note: SQL injection, no-OTP, and open endpoints are **still present**
  here by design — they are fixed in the `fix/data-layer` and `fix/auth` branches.

### 2026-08-11 — Step 2 remediation: `fix/data-layer`
- **Asked:** Continue fixing (priority order).
- **AI did:** Added `db.js` (shared `pg.Pool`, `max: 10`, connection timeout, pool
  error handler). Rewrote all three routes to use the pool. **Parameterized the login
  query** (`WHERE phone = $1`) — kills the SQL injection. Replaced `SELECT *` with
  explicit columns; added `try/catch` to login & admin (no more skipped `client.end()`
  / crash-on-DB-error). Fixes AUTH-02/DATA-01, DATA-02, DATA-04, DATA-05.
- **Verified (human-visible):** SQLi payloads `' OR '1'='1` and `UNION SELECT ...` now
  return **401** (were 200 + token); legit phone still returns a token; unknown phone
  401; ping still persists. 25 concurrent pings used only **8** DB connections (pool
  cap 10) vs 25 connect/teardowns before. OTP-not-verified (AUTH-01) and open endpoints
  (AUTH-03/04) intentionally remain — next branch.

### 2026-08-11 — Step 2 remediation: `fix/auth` (see ADR-0003)
- **Asked:** Continue fixing (priority order).
- **AI did:** Implemented a real two-step OTP flow. New `POST /api/auth/request-otp`
  generates a 6-digit code, stores only its HMAC-SHA256 hash (5-min expiry, attempt
  cap, single-use), delivery stubbed (dev returns `devCode`, prod does not);
  enumeration-resistant response. Rewrote `POST /api/auth/login` to verify the code
  before issuing a token. Added `auth.js` (`signToken`, `requireAuth`, `requireAdmin`),
  a minimal `is_admin` flag, shortened JWT to a configurable **1h** (was 30d), and
  protected `/api/fleet/ping` (requireAuth) and `/api/admin/drivers` (requireAuth +
  requireAdmin). Also added the DATA-03 `fleet_pings` index. Schema updated
  idempotently. Fixes AUTH-01/03/04/05 and DATA-03.
- **Verified (human-visible):** Container (prod mode) — ping & admin without a token →
  **401** (were open); request-otp leaks no code and is identical for unknown numbers.
  Local (dev mode) full path — request-otp → devCode → wrong OTP 401 → correct OTP →
  token → **OTP reuse 401 (single-use)** → ping with token 200 → admin with admin token
  lists drivers → token lifetime **60 min**, `isAdmin:true`. Authz boundary —
  **non-admin driver → admin endpoint 403**; garbage token 401; unknown-phone login 401.

### 2026-08-11 — Step 2 remediation: `fix/node-runtime`
- **Asked:** Continue fixing (priority order).
- **AI did:** Added a JSON 404 handler and a catch-all Express error middleware
  (NODE-02); a `SIGTERM`/`SIGINT` graceful shutdown that stops accepting connections,
  drains the pg pool, then exits, with a 10s hard-cap (NODE-04); bounded
  `requestTimeout`/`headersTimeout` (NODE-05); and `unhandledRejection`/
  `uncaughtException` guards that log and shut down cleanly so the orchestrator can
  restart a fresh process (NODE-01/03).
- **Verified (human-visible):** `GET /nope` → `{"error":"not found"}` 404; `SIGTERM`
  logs "shutting down gracefully" → "Shutdown complete" → clean exit. The restart-policy
  half of NODE-03 (so a crash actually auto-recovers) is added with DOCK-05 and verified
  end-to-end there.

### 2026-08-11 — Step 2 remediation: `fix/api-hygiene`
- **Asked:** Continue fixing (priority order).
- **AI did:** Added `helmet` security headers (API-03), `app.disable("x-powered-by")`
  (API-04), an explicit 16 kb JSON body limit (API-05), rate limiting via
  `express-rate-limit` — a generous global cap plus a strict 20/15-min cap on
  `/api/auth/*` (API-02), and hand-rolled ping payload validation in `validate.js`
  (API-01). Adding deps generated `package-lock.json`, which is now committed (DEP-01).
- **Verified (human-visible):** Response carries HSTS / `X-Content-Type-Options` /
  `X-Frame-Options` and no `X-Powered-By`; ping with `lat:999` or missing `vehicleId`
  → **400** with details, valid ping → 200; 25 rapid auth calls → exactly **20×200
  then 5×429**.

### 2026-08-11 — Step 2 remediation: `fix/deps-docker-cicd`
- **Asked:** Continue fixing (priority order).
- **AI did:** **Dockerfile** — pinned base to `node:22-bookworm-slim` **by digest**
  (was `node:latest`), `npm ci --omit=dev` from the committed lockfile, copy manifests
  first for caching, run as non-root `USER node`, dropped `EXPOSE 22`, added a
  `HEALTHCHECK` (DOCK-01/02/03/04/05, DEP-02). **Compose** — `restart: unless-stopped`
  on app (DOCK-05 / NODE-03). **CI/CD** — split into a `verify` gate (`npm ci`,
  `npm audit --audit-level=high`, `npm test`, image build) that `deploy` depends on;
  immutable `${GITHUB_SHA}` image tag (was `:latest`); Azure **OIDC** login + least-
  privilege `permissions` (CICD-01/02/03).
- **Verified (human-visible):** Image builds via `npm ci`; container runs as `node`
  (non-root), Node **v22** (was v26), healthcheck `healthy`. **Auto-recovery proven** —
  an in-container SIGTERM makes the app self-exit and the restart policy brings it back:
  `RestartCount` 0→1, healthy again, `GET /` 200 (previously a crash meant a permanent
  outage). `npm audit` → 0 vulnerabilities; `npm ci` lockfile check passes.

## Deferred / not done (recorded honestly)
- **SEC-03** git-history scrub (`git filter-repo`/BFG) — rotate-first done; history
  rewrite deferred (disruptive on shared history).
- **AUTH-05** refresh-token/session store; **CICD-04** ACR OIDC (registry cred still
  possible), **CICD-05** SHA-pin actions + image (Trivy) scan; real SMS OTP delivery
  (now an explicit placeholder — see `feat/otp-delivery-placeholder`). All tracked in
  `ISSUES.md`. (Multi-stage image — previously deferred — is now done, see below.)
- **Won't-fix (by design):** AUTH-06 (no passwords), API-06 (CORS fail-closed),
  NODE-06 (no blocking work), auth→OAuth rewrite.

### 2026-08-11 — Refinement: `feat/otp-delivery-placeholder`
- **Asked:** Keep OTP delivery as a placeholder (no real SMS), just make it explicit.
- **AI did:** Extracted delivery into `sms.js` — a clearly-labelled placeholder with a
  stable `sendOtp(phone, code)` seam for a real provider. Production logs only that a
  message was dispatched (never the code); non-production logs the code and still
  returns `devCode` for testing. Wired `request-otp` to call it.
- **Verified (human-visible):** Container (prod) → `[sms:placeholder] OTP dispatched to
  <phone>` with no code and no `devCode` in the response; local (dev) → log shows the
  code and response includes `devCode`.

### 2026-08-11 — Refinement: `build/docker-multistage`
- **Asked:** Add a multi-stage Docker build.
- **AI did:** Converted the Dockerfile to two stages — a `deps` stage that runs
  `npm ci --omit=dev` in isolation, and a `runtime` stage that copies only the
  resolved `node_modules` + source. Base still digest-pinned, non-root, healthcheck,
  `NODE_ENV=production`.
- **Verified (human-visible):** Image builds and runs healthy, non-root (`node`), Node
  v22; all runtime deps `require()` OK; auth still enforced (ping no-token 401). Final
  image contains no `.git`/`docs`; size ~354 MB.

### 2026-08-11 — Step 2 Containerization: `feat/production-container` (ADR-0004)
- **Asked:** Prepare the app to run reliably and securely as a production container,
  optimized for production across seven areas.
- **AI did:** Reworked the container stack. **Dockerfile** — multi-stage with a
  **distroless** runtime (`gcr.io/distroless/nodejs22-debian12`, digest-pinned),
  non-root `USER 65532`, `npm ci --omit=dev --ignore-scripts` + BuildKit cache mount,
  explicit source copy. **config.js** — added `<NAME>_FILE` secret support (also fixed a
  latent bug where the OTP pepper fell back to `process.env.JWT_SECRET`, undefined once
  the secret comes from a file). **server.js/healthcheck.js** — `/healthz` DB-readiness
  route + shell-free healthcheck. **compose** — file-based Docker secrets for
  `DB_PASSWORD`/`JWT_SECRET` (Postgres via `POSTGRES_PASSWORD_FILE`), `read_only` + tmpfs,
  `cap_drop: ALL`, `no-new-privileges`, `init: true` (tini), `stop_grace_period`,
  CPU/memory + log limits. Wrote ADR-0004 and `docs/CONTAINERIZATION.md` (maps all seven
  areas). Secret source files are gitignored.
- **Verified (human-visible):** Image **219 MB**; process runs as **UID 65532** under
  docker-init; `ReadonlyRootfs: true`, `CapDrop: [ALL]`, `no-new-privileges`, mem 256M /
  1 CPU; container env exposes only `*_FILE` paths (no plaintext secret); secret files
  **absent from the image**, mounted only at runtime; `/healthz` → 200; auth flow works
  (login/ping 401 as expected — DB auth + JWT both driven by file secrets); write to
  `/app` blocked `EROFS` while `/tmp` writable; `docker compose stop` drains gracefully
  in ~1 s (`SIGTERM → Shutdown complete`).

### 2026-08-11 — Step 3 Infrastructure as Code: `feat/terraform-infra` (ADR-0005)
- **Asked:** Design the Azure infrastructure as Terraform (compute, PostgreSQL, Key
  Vault, networking, IAM, logging/monitoring, environment separation); justify the
  compute choice; structure it to be maintainable/extensible. No live deploy required.
- **AI did:** Built `infra/terraform/` as single-purpose modules (networking,
  monitoring, identity, container_registry, key_vault, postgres, container_app)
  composed by a `platform` module, with thin `environments/{dev,prod}` roots (own
  state, RG, address space, sizing). Chose **Azure Container Apps** over AKS (justified
  in the infra README + ADR-0005). Private PostgreSQL Flexible Server + private-endpoint
  Key Vault (RBAC); secrets **generated by Terraform** and read via **user-assigned
  managed identity** (AcrPull + Key Vault Secrets User); Log Analytics + App Insights +
  diagnostics; per-env HA/geo-backup/purge-protection. Wrote `infra/terraform/README.md`
  (architecture diagram, ACA-vs-AKS rationale, area-by-area mapping, run/extend guide).
- **Verified (human-visible):** Installed Terraform 1.15.8; `terraform fmt -recursive
  -check` clean; `terraform validate` **Success with no warnings** for both
  `environments/dev` and `environments/prod` against azurerm v4.81 / random v3.9 (fixed
  two provider deprecations along the way). Not run: `terraform apply` (no live
  subscription; not required).

### 2026-08-11 — Consolidated decision log: `docs/decision-log`
- **Asked:** Document all decisions made in a file.
- **AI did:** Wrote [`docs/DECISIONS.md`](DECISIONS.md) — a single canonical log of every
  decision across all steps (process/governance, audit, remediation, auth, reliability,
  containerization, infrastructure), including a consolidated "deliberate non-actions"
  and "deferred" table, cross-referencing the five ADRs and the issue register. Added it
  to the docs index.
- **Verified:** Human-reviewed; links resolve to existing ADRs/docs.

### 2026-08-11 — Step 4 CI/CD: `feat/cicd-pipeline` (ADR-0006)
- **Asked:** Design/improve the CI/CD workflow (Test→Build→Scan→Containerize→Deploy→
  Verify) and explain multi-env, prod controls, env config, approvals/gates, failed
  deploys, rollback.
- **AI did:** Replaced `deploy.yml` with `ci.yml` (test incl. compose integration smoke
  test, security scan: audit/gitleaks/hadolint/Trivy, build+image scan+SBOM), `cd.yml`
  (build-once, Trivy-gate, push SHA, promote dev→prod), a reusable `deploy-env.yml`
  (deploy+verify+**rollback**), and `infra.yml` (Terraform fmt/validate + gated
  plan/apply). Added `scripts/smoke-test.sh` (shared by CI test + CD verify). Added
  `ignore_changes` on the container image so Terraform owns config and CD owns the image.
  Wrote `docs/CICD.md` (pipeline + the six approach questions + required GitHub config)
  and ADR-0006.
- **Verified (human-visible):** `actionlint` clean on all four workflows (it caught a
  real `needs` bug, fixed); `shellcheck` clean on the smoke test; the **smoke test runs
  5/5 green against the live docker compose stack** (the exact CI/CD logic);
  `terraform validate` still clean after the `ignore_changes` edit. Not run: the deploy
  jobs (no live Azure; not required).

### 2026-08-11 — Step 5 Security model: `docs/security-model`
- **Asked:** Design a security model for the app + infra (secrets, Key Vault, managed
  identity, RBAC, service-to-service, env config) and define network boundaries
  (public vs private, secured comms); no app changes — document in a separate file.
- **AI did:** Wrote [`docs/SECURITY.md`](SECURITY.md) — principles, secret lifecycle,
  Key Vault posture, user-assigned managed identity, least-privilege Azure + app RBAC,
  authenticated+encrypted service-to-service matrix, per-env config/secret isolation, a
  network trust-zone diagram with a public/private table, "no secrets in repo/images"
  controls, and a residual-risk table. Synthesizes what's already implemented (config.js
  _FILE, Terraform KV/MI/RBAC, private endpoints, file secrets, gitleaks) into one model.
  Added it to the docs index. **No application/infra code changed** (per instruction).
- **Verified:** All 13 cross-reference links resolve to existing files.

### 2026-08-11 — Architecture diagram: `docs/architecture-diagram`
- **Asked:** Create a short architecture diagram of the proposed Azure setup showing how
  the major components interact (clients, ingress, compute, PostgreSQL, Key Vault,
  identity, networking, monitoring, CI/CD).
- **AI did:** Added [`docs/ARCHITECTURE.md`](ARCHITECTURE.md) with a Mermaid diagram
  covering all nine components and their interactions (request path, CI/CD path, MI
  least-privilege grants, TLS service-to-service, private endpoints, telemetry), plus a
  short "how to read it" and public-vs-private note. Committed a rendered PNG
  (`docs/images/architecture.png`) as a fallback. No code changed.
- **Verified:** Rendered the Mermaid with mermaid-cli (validates syntax) → clean PNG;
  reviewed the image for clarity.

### 2026-08-11 — Step 7 Operations & observability: `feat/observability` (ADR-0007)
- **Asked:** Define how to operate/troubleshoot in prod — health + readiness endpoints,
  structured logging, and the metrics/logs/alerts that matter (what/condition/why per
  alert). Two of the three "must include" items were real gaps, so I implemented them.
- **AI did:** Added [`logger.js`](../logger.js) (structured JSON-lines, correlation id)
  and wired request logging + `logger.*` throughout (server.js, db.js). **Split the
  probes:** `/healthz` = liveness (no deps), new `/readyz` = readiness (DB check); updated
  the ACA probes (liveness→/healthz, readiness→/readyz), the smoke test, and the
  Dockerfile COPY list (added logger.js). Wrote [`OPERATIONS.md`](OPERATIONS.md) (endpoint
  semantics, structured logging + KQL, metrics, a 10-alert catalogue with
  what/condition/why, a troubleshooting runbook, procedures) and ADR-0007.
- **Verified (human-visible):** `node --check`/`shellcheck`/`terraform validate` clean;
  live stack shows **structured JSON logs** (server-started + per-request with
  requestId/status/durationMs); smoke test **6/6** (now incl. /healthz + /readyz);
  **key demo** — with the DB stopped, `/healthz`→200 while `/readyz`→503 and the app does
  **not** crash-loop, then `/readyz` recovers when the DB returns. (Also caught a real
  bug: logger.js was missing from the Dockerfile COPY list — fixed.)

### 2026-08-11 — Final report: `docs/final-report`
- **Asked:** Write a plain-language engineering report covering initial assessment,
  issues, changes, architecture, trade-offs, security, database, deployment, monitoring,
  assumptions/constraints, known limitations, cost, scalability, and next steps; briefly
  note (one line) how complex errors were found.
- **AI did:** Wrote [`REPORT.md`](../REPORT.md) at the repo root covering all sections in
  simple language, with one-line "how I found it" notes for the non-obvious issues
  (crash-on-request, SQLi, no-OTP, admin dump, API-07). Added a deliverables pointer to
  the root README. Synthesis of the whole assessment — no code changed.
- **Verified:** All cross-reference links resolve.

<!-- Append new entries above this line as work proceeds. -->
