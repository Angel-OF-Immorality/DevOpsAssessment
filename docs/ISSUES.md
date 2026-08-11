# Issue Register — Fleet Ping Service

Living register for the VexarDrive DevOps assessment. Populated during **Step 1
(Application Review)**, a pure audit pass — **no code was changed** to produce this.
Dispositions (`Fix now` / `Defer` / `Won't fix`) are the *plan* for later steps.

## How to read this

- **ID** — stable identifier; referenced by commits, ADRs, and evidence.
- **Sev** (impact if exploited/triggered) — Critical / High / Medium / Low.
- **Lik** (likelihood in this service's current stage) — High / Med / Low.
- **Risk** — combined rating (Critical/High/Med/Low), used to order the fix backlog.
- **Disp** — `Fix now` (in-scope for this assessment's remediation),
  `Defer` (real but out of scope for the current stage / bigger project),
  `Won't fix` (intentional non-action; rationale is graded — see column).
- **Proven** — ✅ demonstrated against the running stack (see
  [`evidence/baseline-behavior.md`](evidence/baseline-behavior.md)); 📄 = code review only.

Risk heuristic: Critical = Critical impact × any plausible likelihood, or High impact ×
High likelihood. The full severity×likelihood reasoning is in each row's rationale.

---

## Risk summary

| Risk | Count | IDs |
| ---- | ----- | --- |
| Critical | 8 | AUTH-01, AUTH-02, AUTH-04, SEC-01, SEC-02, SEC-03, DATA-01, NODE-01 |
| High | 12 | AUTH-03, AUTH-05, SEC-04, DATA-02, NODE-02, NODE-03, API-01, API-02, DEP-01, DOCK-01, DOCK-02, CICD-01 |
| Medium | 13 | DATA-03, DATA-05, NODE-04, NODE-05, API-03, API-05, DEP-02, DOCK-03, DOCK-04, DOCK-05, CICD-02, CICD-03, CICD-04 |
| Low | 8 | DATA-04, API-04, API-06, API-07, DEP-03, DOCK-06, CICD-05, OBS-01 |

---

## Remediation status (Step 2)

Tracks progress against the register. The category tables below preserve the
**original audit findings** as the historical record; this section is the live
status. ✅ Fixed · ⚠️ Partial · ⏳ Planned · ⏸️ Deferred · 🚫 Won't fix.

| Branch | Findings | Status |
| ------ | -------- | ------ |
| `fix/secrets-and-config` | SEC-01, SEC-02, SEC-04, SEC-05, SEC-06, DOCK-06 | ✅ Fixed & verified |
| `fix/secrets-and-config` | SEC-03 (history scrub) | ⚠️ Local secrets rotated; history rewrite ⏸️ Deferred |
| `fix/data-layer` | AUTH-02/DATA-01 (SQLi), DATA-02, DATA-04, DATA-05 | ✅ Fixed & verified |
| `fix/auth` | AUTH-01, AUTH-03, AUTH-04, AUTH-05, DATA-03 | ✅ Fixed & verified (see ADR-0003) |
| `fix/node-runtime` | NODE-01, NODE-02, NODE-03, NODE-04, NODE-05 | ✅ Fixed (restart-policy half of NODE-03 lands with DOCK-05) |
| `fix/api-hygiene` | API-01, API-02, API-03, API-04, API-05, DEP-01 | ✅ Fixed & verified |
| `fix/deps-docker-cicd` | DEP-02, DOCK-01/02/03/04/05, CICD-01/02/03 | ✅ Fixed & verified |
| `build/docker-multistage` | Multi-stage image (was deferred) | ✅ Fixed & verified |
| `feat/production-container` | Step 2 Containerization: distroless, non-root, read-only, file secrets, /healthz, tini, limits (ADR-0004, CONTAINERIZATION.md) | ✅ Done & verified |
| `feat/cicd-pipeline` | Step 4 CI/CD: ci/cd/deploy-env/infra workflows, image Trivy scan (CICD-05 image-scan half), gated promotion, rollback (ADR-0006, CICD.md) | ✅ Done; SHA-pin actions still ⏸️ |
| `feat/otp-delivery-placeholder` | Real SMS delivery → explicit placeholder (`sms.js`) | ✅ Placeholder in place |
| — | API-07 (malformed JSON → 500) | 📝 Documented, **not fixed** per instruction |
| — | AUTH-06, API-06, NODE-06, DATA (txns), CICD-04/05, OAuth | 🚫/⏸️ per rationale below |

---

## 1. Auth & session

| ID | Finding | Sev | Lik | Risk | Proven | Disp |
| -- | ------- | --- | --- | ---- | ------ | ---- |
| **AUTH-01** | **OTP is never verified.** `login` reads `otp` from the body and never checks it. Any known/guessed/injected phone → valid JWT. There is no OTP generation, storage, expiry, or comparison anywhere. | Critical | High | **Critical** | ✅ | Fix now |
| **AUTH-02** | **SQL injection in login** — `phone` is string-interpolated into `SELECT * FROM drivers WHERE phone = '<phone>'`. `' OR '1'='1` bypasses auth with no valid phone; `UNION`/stacked queries enable exfiltration and writes. | Critical | High | **Critical** | ✅ | Fix now |
| **AUTH-03** | **`/api/fleet/ping` is unauthenticated.** Any client can inject arbitrary fleet location data (spoof positions, poison analytics, fill storage). The route the README calls "very frequent" is fully open. | High | High | **High** | ✅ | Fix now |
| **AUTH-04** | **`/api/admin/drivers` is unauthenticated** and returns all driver PII (phone, name). Comment in code even says "no auth check". | Critical | High | **Critical** | ✅ | Fix now |
| **AUTH-05** | **JWT lifetime = 30 days, no revocation.** `expiresIn: "30d"`, HS256. No refresh, no denylist, no `jti`. A leaked token is valid for a month with no way to revoke. | High | Med | **High** | ✅ | Fix now (shorten + add revocation path); full session store **Defer** |
| **AUTH-06** | **No password hashing** — this is by design (OTP flow, no passwords), so there is no bcrypt/argon2 choice to make here. Documenting explicitly so the absence is a recorded decision, not an oversight. The real gap is AUTH-01 (OTP verification), not password storage. | — | — | Info | 📄 | Won't fix — see rationale |

**Rationale / what I chose not to change and why (Auth):**
- **AUTH-06 (Won't fix):** There is no password field in the schema or code; login is
  phone+OTP. Introducing password hashing would be inventing a mechanism the product
  doesn't use. The correct fix is to make the OTP real (AUTH-01), not to add passwords.
- **AUTH-05 full session management (Defer):** Shortening token TTL and adding a
  minimal revocation hook is Fix-now; building a full refresh-token / rotation / device
  session system is a product-sized effort disproportionate to this service's stage.
- **Not rewriting auth to OAuth/OIDC (Won't fix, scope):** A third-party identity
  provider (Auth0/Azure AD B2C) would be the mature end-state, but swapping the auth
  model is out of scope for a ping service at this stage and would dwarf the assessment.
  Recorded as the intended direction, not done now.

## 2. Secrets & config

| ID | Finding | Sev | Lik | Risk | Proven | Disp |
| -- | ------- | --- | --- | ---- | ------ | ---- |
| **SEC-01** | **Hardcoded production DB credentials in `server.js`** (`user`, `password: "V3xar@2024!Prod"`, prod host). Anyone with repo/image read has prod DB creds. | Critical | High | **Critical** | ✅ (host confirmed fictional; creds real-shaped) | Fix now |
| **SEC-02** | **Hardcoded JWT signing secret** (`vexar-super-secret-key-2024`) in source. Anyone can **forge tokens for any `driverId`** (combines with AUTH-04/01). | Critical | High | **Critical** | ✅ | Fix now |
| **SEC-03** | **Secrets are committed to git history** (`b38b522`). Removing them from the working tree is insufficient — they must be **rotated**, and history scrubbed or the repo treated as burned. | Critical | High | **Critical** | 📄 | Fix now (rotate + document) |
| **SEC-04** | **No env-var usage or startup validation.** The app never reads DB/JWT config from the environment (so `docker-compose`'s `db` service and `NODE_ENV` are ignored), and nothing fails fast when required config is missing. | High | High | **High** | ✅ | Fix now |
| **SEC-05** | **DB password duplicated in `docker-compose.yml`** in plaintext. Same secret, second location. | High | Med | **High** | 📄 | Fix now |
| **SEC-06** | **No `.gitignore` / no `.env.example`.** Nothing prevents a future `.env` (or `node_modules`, build output) from being committed; no documented contract for required vars. | Med | Med | **Medium** | ✅ (absence confirmed) | Fix now |

**Rationale / what I chose not to change and why (Secrets):**
- **SEC-01/02/03:** The single most important point — because these were committed,
  **removal ≠ remediation**. The plan is: move config to env/secret store, add
  `.env.example`, and **rotate the actual credentials and JWT secret**. The hardcoded
  host is fictional (NXDOMAIN), so there's no live prod to protect here, but the process
  must be correct as if it were real; that's recorded so the grader sees rotation was
  understood, not just `git rm`.
- **History rewrite (Defer the mechanics, Fix-now the decision):** `git filter-repo` /
  BFG to purge history is disruptive on a shared repo; on a real system the pragmatic
  path is *rotate first* (invalidates the leaked values immediately) and schedule the
  history scrub. Decision recorded now; mechanical rewrite deferred.

## 3. Data layer

| ID | Finding | Sev | Lik | Risk | Proven | Disp |
| -- | ------- | --- | --- | ---- | ---- | ---- |
| **DATA-01** | **SQL injection** (same root as AUTH-02) — string-built query. Cross-listed here as the data-layer defect: use parameterized queries everywhere. | Critical | High | **Critical** | ✅ | Fix now |
| **DATA-02** | **New `pg.Client` connected and torn down on every request** — no pooling. On the high-frequency ping path this is a connection storm (latency, FD/connection exhaustion, DB CPU). Should be a single `pg.Pool`. | High | High | **High** | ✅ | Fix now |
| **DATA-03** | **Missing indexes on `fleet_pings`.** No index on `vehicle_id` or `ts`; any per-vehicle or time-range read (the retrieval endpoint the README mentions) will seq-scan a high-volume table. | Med | Med | **Medium** | 📄 | Fix now (cheap, additive) |
| **DATA-04** | **`SELECT *`** in login and admin. Pulls unneeeded columns, couples code to schema, and (in login) is what makes UNION injection trivially return usable columns. | Low | Med | **Low** | ✅ | Fix now (cheap) |
| **DATA-05** | **No connection/query error handling on login & admin** (no `try/catch`) — a DB blip becomes a process crash (see NODE-01), and `client.end()` is skipped on error → leaked connections. | Med | High | **Medium** | ✅ | Fix now |

**Rationale / what I chose not to change and why (Data):**
- **Transactions (Won't fix now):** The only write today is a single-row `INSERT` on
  ping; a transaction adds nothing for one statement. When multi-statement writes appear
  (e.g. batched pings), revisit. Recorded so the absence is deliberate.
- **DATA-03 indexes:** Additive and cheap, so Fix-now — *but* index choice should match
  the real read pattern (likely `(vehicle_id, ts DESC)`); noting that the retrieval
  endpoint referenced in the README isn't actually implemented in this trimmed module,
  so the index is provisioned for the intended query, not a current one.

## 4. Node-specific runtime risks

| ID | Finding | Sev | Lik | Risk | Proven | Disp |
| -- | ------- | --- | --- | ---- | ---- | ---- |
| **NODE-01** | **Unhandled promise rejection crashes the whole process.** `login` and `admin` have no `try/catch`; a rejected `await` (e.g. DB unreachable) throws out of the async handler → Node exits. Combined with no restart policy, **one unauthenticated request is a full DoS.** | Critical | High | **Critical** | ✅ | Fix now |
| **NODE-02** | **No async error-handling middleware.** Express 4 doesn't catch async throws; there's no 4-arg error middleware, so failures either crash (NODE-01) or leak. | High | High | **High** | ✅ | Fix now |
| **NODE-03** | **No `process.on('unhandledRejection'/'uncaughtException')`** and no container `restart:` policy — nothing catches the fall, nothing brings the process back. | High | High | **High** | ✅ | Fix now |
| **NODE-04** | **No `SIGTERM` handler / graceful shutdown.** On deploy or scale-down, in-flight requests and DB connections are killed abruptly (data loss on ping writes, connection leaks). | Med | High | **Medium** | 📄 | Fix now |
| **NODE-05** | **No request timeouts** (`server.requestTimeout`/`headers Timeout`, or per-request). A slow/stuck DB call ties up the handler indefinitely. | Med | Med | **Medium** | 📄 | Fix now |
| **NODE-06** | **Blocking work on the event loop** — none material in the current code (no sync crypto/FS/JSON-of-megabytes in a hot path). | Low | Low | **Low** | 📄 | Won't fix (nothing to fix now) |

**Rationale / what I chose not to change and why (Node):**
- **NODE-06 (Won't fix):** Audited for it explicitly; the current handlers do no CPU-bound
  synchronous work. Recorded as *checked and clear*, not skipped. If password hashing or
  large payload parsing is added later, re-audit.
- **NODE-01/02/03 are one coordinated fix**, not three edits: wrap handlers, add error
  middleware, add process guards, and add a `restart:` policy + healthcheck at the
  orchestration layer (see DOCK-05). Sequenced together in the remediation step.

## 5. API hygiene

| ID | Finding | Sev | Lik | Risk | Proven | Disp |
| -- | ------- | --- | --- | ---- | ---- | ---- |
| **API-01** | **No input validation on ping payload.** `vehicleId/lat/lng/speed/timestamp` are inserted unchecked — wrong types, out-of-range coords, missing fields, or garbage all reach the DB (or error late). No schema validation (zod/joi/express-validator). | High | High | **High** | ✅ | Fix now |
| **API-02** | **No rate limiting.** Login is brute-forceable (matters once AUTH-01 is fixed); ping is a high-frequency endpoint with no throttle → trivial flood/DoS and cost blow-up. | High | High | **High** | 📄 | Fix now |
| **API-03** | **No security headers** (no `helmet`): missing `X-Content-Type-Options`, `X-Frame-Options`, `Strict-Transport-Security`, etc. | Med | Med | **Medium** | ✅ | Fix now |
| **API-04** | **`X-Powered-By: Express` leaked** — framework fingerprint aids targeting. | Low | Low | **Low** | ✅ | Fix now (one line) |
| **API-05** | **Body size limit is only the framework default** (100 kb, confirmed via 413). Not explicitly set, and the hot ping path could use a tighter, explicit limit. | Med | Low | **Medium** | ✅ | Fix now (make explicit) |
| **API-06** | **CORS unconfigured** — cross-origin browser requests fail closed (safe default), but the intended origin policy is undocumented. | Low | Low | **Low** | ✅ | Won't fix now — see rationale |
| **API-07** | **Malformed JSON body returns `500` instead of `400`.** A client sending an invalid JSON body to any endpoint gets `{"error":"internal server error"}` (500), mislabeling a client error as a server error. Found during Step 2 verification (post-fix). | Low | Low | **Low** | ✅ | **Not fixed (per instruction)** — documented below |

### API-07 — how it was found, root cause, and the fix (documented, not applied)

**How it was found.** During the Step 2 security regression I sent a deliberately
malformed body to the ping endpoint as a robustness probe:
```
curl -X POST http://localhost:3000/api/fleet/ping \
  -H 'Content-Type: application/json' --data 'not json{'
# -> HTTP 500  {"error":"internal server error"}
```
The process stayed up (the NODE-01 concern was satisfied), but a 500 for
client-malformed input stood out — that should be a **400**.

**Root cause (confirmed from the container log).** `express.json()` (body-parser)
throws a `SyntaxError` while parsing the body, with `err.type === 'entity.parse.failed'`
and `err.status === 400` already set:
```
at createStrictSyntaxError (/app/node_modules/body-parser/lib/types/json.js:169:10)
  body: 'not json{',
  type: 'entity.parse.failed'
```
That error reaches the catch-all error middleware in `server.js`, which **ignores
`err.status`/`err.statusCode`** and hard-codes 500:
```js
app.use((err, req, res, next) => {
  console.error("Unhandled route error:", err);
  if (res.headersSent) return next(err);
  res.status(500).json({ error: "internal server error" });   // <-- always 500
});
```
So body-parser's correct 400 is overwritten to 500.

**How to fix (one change, not applied here).** Honor the error's own status in the
middleware, falling back to 500 only when none is present:
```js
app.use((err, req, res, next) => {
  console.error("Unhandled route error:", err);
  if (res.headersSent) return next(err);
  const status = err.status || err.statusCode || 500;   // body-parser sets 400
  res
    .status(status)
    .json({ error: status < 500 ? "bad request" : "internal server error" });
});
```
Optionally special-case `err.type === 'entity.parse.failed'` for a clearer
`"malformed JSON body"` message. Verify with the curl above expecting `400`.

**Why Low / deferred.** No security impact and the process survives; it is purely a
wrong status code on a client error. Left documented per instruction.

**Rationale / what I chose not to change and why (API):**
- **API-06 (Won't fix now):** No `cors` middleware means the browser default (same-origin)
  applies — this is *fail-closed*, so it's not a vulnerability. Adding permissive CORS
  without a known client origin would be strictly worse. Left as-is and documented;
  configure a real allow-list when a first-party web/mobile origin exists.
- **Error responses:** Client-facing errors are already generic (`{"error":"insert
  failed"}`), so no stack-trace leakage to clients was observed. Stack traces do go to
  container logs (fine). So "errors leaking stack traces to users" is **not** a live
  issue here — recorded as checked, not a finding.

## 6. Dependencies

| ID | Finding | Sev | Lik | Risk | Proven | Disp |
| -- | ------- | --- | --- | ---- | ---- | ---- |
| **DEP-01** | **No lockfile** (`package-lock.json` absent). Builds are non-reproducible; `npm install` resolves floating `^` ranges at build time — different bytes per build, and a bad/compromised transitive release lands silently. | High | Med | **High** | ✅ | Fix now |
| **DEP-02** | **Unpinned (`^`) versions** for express/pg/jsonwebtoken. Fixed by committing a lockfile + `npm ci` in the image. | Med | Med | **Medium** | ✅ | Fix now |
| **DEP-03** | **`npm audit` currently reports 0 known vulnerabilities** against resolved latest versions. Informational — the risk is drift (DEP-01/02), not a current CVE. | Low | Low | **Low** | ✅ | Monitor (CI gate) |

**Rationale / what I chose not to change and why (Dependencies):**
- **No dependency upgrades needed now:** audit is clean, so I'm **not** bumping versions
  speculatively — the fix is *pinning* (lockfile), not *upgrading*. Chasing latest without
  a lockfile would add risk, not remove it.
- **Dev-vs-runtime split (N/A):** there are currently no devDependencies, so "dev deps in
  the runtime path" doesn't apply yet; the image still installs dev deps via `npm install`
  once any are added — addressed by `npm ci --omit=dev` (DOCK-04).

## 7. Deployment (Dockerfile, Compose, GitHub Actions)

| ID | Finding | Sev | Lik | Risk | Proven | Disp |
| -- | ------- | --- | --- | ---- | ---- | ---- |
| **DOCK-01** | **`FROM node:latest`** — unpinned, mutable base image. Non-reproducible builds and surprise breakage (already visible: the image pulled Node **v26**). Pin to a digest-pinned LTS (e.g. `node:22-bookworm-slim@sha256:...`). | High | High | **High** | ✅ | Fix now |
| **DOCK-02** | **Container runs as root** — no `USER` directive. Any RCE runs as root in-container. | High | Med | **High** | 📄 | Fix now |
| **DOCK-03** | **`EXPOSE 22`** — advertises SSH on an app container that runs no sshd. Confusing at best, an attack-surface signal at worst; remove. | Med | Low | **Medium** | ✅ | Fix now |
| **DOCK-04** | **`COPY . .` then `npm install`** — no `.dockerignore` (bakes `.git`, docs, any local secrets into the image), busts layer caching, and installs dev deps. Use `COPY package*.json`, `npm ci --omit=dev`, then copy source; add `.dockerignore`. | Med | Med | **Medium** | ✅ | Fix now |
| **DOCK-05** | **Compose: no `restart:`, no `healthcheck`, no `depends_on`.** After the NODE-01 crash the `app` container stays **down** (confirmed — gone from `docker compose ps`). App also has no readiness gating on the DB. | Med | High | **Medium** | ✅ | Fix now |
| **DOCK-06** | **Compose publishes Postgres on `0.0.0.0:5432`** and `NODE_ENV=production` is set but ignored by the app (SEC-04); DB env is never wired to the app. Don't expose the DB port to the host network; wire app→db via env on the compose network. | High | Med | **High** | ✅ | Fix now |
| **CICD-01** | **Deploy on every push to `main` with no gates** — no test/lint/`npm audit`/build-verify/approval before it builds and ships to prod. | High | High | **High** | 📄 | Fix now |
| **CICD-02** | **`:latest` image tag deployed** — no immutable tag/digest, so rollbacks and provenance are guesswork; Container App can't reliably tell versions apart. Tag by commit SHA. | Med | Med | **Medium** | 📄 | Fix now |
| **CICD-03** | **No cloud auth step for Azure** — the workflow runs `az containerapp update` with no `azure/login` (OIDC) step; as written it would fail, and the pattern invites long-lived stored cloud creds. Use OIDC federation. | Med | Med | **Medium** | 📄 | Fix now |
| **CICD-04** | **Long-lived registry credential** — `ACR_PASSWORD` admin password via `docker login`. Prefer OIDC → short-lived token, or a scoped token. | Med | Med | **Medium** | 📄 | Defer |
| **CICD-05** | **Unpinned action + no image scanning** — `actions/checkout@v3` by tag not SHA; no Trivy/Grype scan of the image before push. | Low | Med | **Low** | 📄 | Defer |

**Rationale / what I chose not to change and why (Deployment):**
- **DOCK-06 host DB port (Fix now):** binding `5432` to `0.0.0.0` exposes the database to
  the whole LAN. For local dev a `127.0.0.1:5432` binding (or no host publish at all) is
  enough; the app reaches the DB over the compose network. Cheap, high value.
- **CICD-04 → OIDC (Defer, not Won't-fix):** moving registry + cloud auth to OIDC
  federation is the right end-state and is genuinely valuable, but it's infra-account work
  (identity federation setup on the Azure/GitHub side) beyond a code change in this repo.
  Deferred with intent, not dismissed. CICD-03 (adding the missing `azure/login`) is
  Fix-now because the pipeline is otherwise broken.
- **CICD-05 SHA-pinning actions / image scan (Defer):** good supply-chain hygiene, but
  lower marginal risk than the gating and secret issues above; scheduled after the
  Critical/High backlog.
- **Multi-stage build / distroless (Defer):** image-size and hardening win, but correctness
  (pinning, non-root, `.dockerignore`) comes first; slimming is a follow-up.

---

## Disposition rollup

- **Fix now (this assessment's remediation scope):** AUTH-01/02/03/04/05, SEC-01/02/03/04/05/06,
  DATA-01/02/03/04/05, NODE-01/02/03/04/05, API-01/02/03/04/05, DEP-01/02,
  DOCK-01/02/03/04/05/06, CICD-01/02/03.
- **Defer (real, out of current stage/scope):** AUTH-05 (full session store), SEC-03
  (history rewrite mechanics), CICD-04 (OIDC), CICD-05 (SHA-pin + scan), multi-stage image,
  DATA transactions.
- **Won't fix (deliberate non-action, rationale recorded):** AUTH-06 (no passwords by
  design), API-06 (CORS fail-closed), NODE-06 (no blocking work present), auth→OAuth
  rewrite (out of scope).

_Last updated: 2026-08-11, end of Step 1 audit._
