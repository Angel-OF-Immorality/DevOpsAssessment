# Fleet Ping Service — Engineering Report

A plain-language write-up of how I approached the assessment and why I made the
decisions I did. Deeper detail lives in [`docs/`](docs/) (decision log, ADRs, issue
register, security model, operations runbook); this is the narrative.

**Note on method:** I treated every step as "make it real and prove it." Almost every
finding and fix was checked against a running copy of the service, not just reasoned
about. Where I found something non-obvious, I say in one line how I found it.

---

## 1. Initial assessment of the repository

The repo is a small Node.js/Express service that receives GPS "pings" from fleet
vehicles and logs drivers in. It ran, but it was a deliberately vulnerable demo:
hardcoded production database credentials, a hardcoded JWT secret, SQL built by string
concatenation, an admin endpoint with no authentication, a new database connection per
request, no input validation, no tests, and a container/CI setup that shipped straight
to production on every push.

I got it running with `docker compose up`, hit every endpoint with curl, and recorded
the baseline **before changing anything**, so there was a clean record of what was
wrong. (I confirmed the hardcoded production database host was fictional — `nslookup`
returned NXDOMAIN — before running anything, so there was no risk of touching a real
system.)

## 2. Issues identified

I recorded **40 findings** with severity × likelihood and a "fix now / defer / won't
fix" decision for each (full register: [docs/ISSUES.md](docs/ISSUES.md)). The serious
ones, and how I confirmed them on the running app:

- **Login never checked the OTP** — sending a wrong code, or no code, still returned a
  valid token. *(Found by posting a wrong OTP to the running app.)*
- **SQL injection** let you log in with no valid account. *(Found by sending
  `' OR '1'='1` as the phone.)*
- **Admin endpoint dumped every driver's data with no auth.** *(Found by curling it with
  no token.)*
- **One bad request crashed the whole service** and nothing restarted it. *(Found when a
  single login request killed the container and it stayed dead.)*
- **Secrets hardcoded in source** (and in git history).
- Connection-per-request, no validation, no rate limiting, no security headers, no
  lockfile, unpinned `node:latest` base image, container ran as root, DB port exposed to
  the network, and a CI pipeline with no gates.

## 3. Changes made and why

I worked in small, reviewed branches (one concern each), verifying every change against
the running stack. In priority order:

1. **Secrets & config** → moved everything to environment variables with fail-fast
   startup validation; rotated the exposed values. *Why: nobody should find production
   credentials in the code.*
2. **Data layer** → one shared connection pool; parameterized the login query. *Why:
   kills the SQL injection and stops the connection storm on the high-traffic ping path.*
   (Verified: the injection payloads that used to return tokens now return 401.)
3. **Authentication** → a real two-step OTP flow (hashed, expiring, single-use,
   attempt-capped); shortened tokens from 30 days to 1 hour; put auth on the ping and
   admin endpoints. *Why: this is the core security hole.*
4. **Reliability** → error handling, graceful shutdown, and process guards so the service
   recovers instead of dying. *Why: one request should never take the service down.*
5. **API hygiene** → input validation, rate limiting, security headers, a lockfile.
6. **Packaging** → multi-stage, distroless, non-root, read-only container with file-based
   secrets and a healthcheck.
7. **Observability** → structured JSON logging and separate liveness/readiness endpoints.

After all fixes, I re-ran the original attacks against the service: every one is now
blocked.

## 4. Architecture decisions

The proposed cloud setup (Terraform, [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)):

- **Compute: Azure Container Apps, not Kubernetes (AKS).** It's a single stateless
  container. Container Apps gives managed HTTPS, autoscaling, and built-in identity/secret
  integration with no cluster to run. AKS would be running Kubernetes for one service.
- **Database: Azure Database for PostgreSQL Flexible Server, private** (no public
  endpoint).
- **Secrets: Azure Key Vault**, read by the app through a **managed identity** — no
  passwords stored anywhere.
- **Networking:** one virtual network with separate subnets for compute, database, and
  private endpoints; the database and vault are not reachable from the internet.
- **Structure:** small reusable Terraform modules composed by one "platform" module, with
  thin `dev` and `prod` roots — so adding an environment is a copy with different numbers,
  not new code.

## 5. Important trade-offs

- **Container Apps vs AKS** — chose simplicity and lower operational cost over the
  flexibility of Kubernetes (which we don't need yet).
- **Distroless image** — smallest attack surface, but no shell for debugging; accepted and
  documented (use a temporary debug sidecar).
- **Rebuilt auth properly instead of a quick patch** — more work now, but a patched-over
  auth system is the kind of thing that comes back to bite you.
- **Fix vs pin dependencies** — the audit was clean, so I *pinned* versions (lockfile)
  rather than chasing upgrades, which would add risk without benefit.
- **"Build once, deploy many"** in CI/CD — the same image is promoted dev→prod, so what's
  tested is exactly what ships.

## 6. Security approach

Defense in depth (full model: [docs/SECURITY.md](docs/SECURITY.md)):

- **Identity over passwords.** Machine-to-machine access uses managed identity / OIDC
  tokens, not stored credentials.
- **Secrets** are generated by Terraform, stored only in Key Vault, and delivered to the
  app at runtime (via managed identity in the cloud, or file mounts locally). Never in
  code, images, logs, or Terraform state.
- **Least privilege** RBAC scoped to each resource (the app can *read* secrets and *pull*
  images, nothing more); read and write duties are held by different identities.
- **Private by default** — only the app's HTTPS ingress is public; the database, vault,
  and registry are private.
- Fail-closed defaults, security headers, rate limiting, short-lived tokens, and a
  gitleaks secret-scan in CI.

## 7. Database strategy

- **Managed PostgreSQL Flexible Server**, private, with TLS enforced.
- **Connection pooling** in the app (was a fresh connection per request — the biggest
  scaling risk on the ping path).
- **Parameterized queries** everywhere (no more string-built SQL).
- **An index** on the ping table for per-vehicle, time-ordered reads.
- **Per-environment sizing:** dev runs a cheap burstable instance with no HA; prod runs a
  general-purpose instance with zone-redundant high availability and geo-redundant
  backups.
- **Rotation** flows through Key Vault. The one gap: the app currently connects as the
  admin user — a least-privilege application role is the next step (it needs a SQL
  migration, not just Terraform).

## 8. Deployment strategy

A gated pipeline (full detail: [docs/CICD.md](docs/CICD.md)):

**Test → Security Scan → Build → Containerize → Deploy → Verify.**

- Every pull request runs tests (including an integration smoke test against a real
  compose stack), security scans (dependencies, secrets, Dockerfile, image), and a build.
- On merge, the image is built once, scanned, and pushed with an immutable commit-SHA tag,
  then promoted **dev → production**.
- **Production is gated** behind a required-reviewer approval and only receives an image
  that already passed a successful dev deploy.
- **Verification** runs the same smoke test against the deployed URL; if it fails, the
  pipeline **automatically rolls back** to the previously running image.
- Terraform owns the app's configuration; the pipeline owns the image — so the two don't
  fight.

## 9. Monitoring approach

Operations guide: [docs/OPERATIONS.md](docs/OPERATIONS.md).

- **Two health endpoints:** `/healthz` (liveness — is the process up?) and `/readyz`
  (readiness — is the database reachable?). Keeping them separate means a brief database
  outage *drains* traffic instead of *restarting* every replica. (Verified: with the DB
  stopped, `/healthz` stays 200, `/readyz` returns 503, and the app does not crash-loop.)
- **Structured JSON logs** with a request-correlation id, so a client report can be traced
  to exact log lines, and logs are queryable in Log Analytics without parsing.
- **A defined alert set** with, for each, what to watch / what triggers it / why it
  matters: service errors, database down, crash loops, latency, saturation, database
  connections and storage, auth abuse, Key Vault failures, and "fleet went quiet."

## 10. Assumptions and constraints

- The production database host in the original code is **fictional**, so it was safe to
  test against a local database.
- **No live Azure subscription** was available (and none was required), so the Terraform
  is validated, not applied.
- The upstream repository is **read-only** to me, so all work is committed locally on
  branches (nothing pushed).
- Auth is **phone + OTP by design** — there are no passwords, so there's no password
  hashing to add.
- I installed the tooling this needed (Docker, Terraform, linters) as I went.

## 11. Known limitations

- **No real automated tests** yet — `npm test` is a placeholder; the CI gate leans on the
  integration smoke test. This is the biggest gap.
- **Rate limiting** is in-memory and per-IP, so it isn't correct across multiple replicas
  and can wrongly throttle many devices behind one network. It should key per-driver and
  use a shared store.
- **Old secrets remain in git history** (rotated, but not scrubbed).
- **OTP delivery is a placeholder** — no real SMS provider is wired in.
- The app uses the **database admin login** (least-privilege role pending).
- One cosmetic bug left **documented, not fixed** on instruction: a malformed JSON body
  returns 500 instead of 400. *(Found during post-fix smoke testing by sending a broken
  body; root cause confirmed in the container log — the error handler ignores the 400 the
  parser already set.)*
- Not deployed to live Azure.

## 12. Cost considerations

- **Container Apps** bills for what you use. Dev can scale to zero (near-zero idle cost);
  prod keeps a small always-on floor.
- **PostgreSQL is the main cost driver** — especially in prod, where zone-redundant HA
  roughly doubles the compute and geo-backup adds storage. Dev uses a cheap burstable tier.
- **Logs** can add up on the high-frequency ping path; log sampling and short retention on
  dev keep this in check.
- **Registry** and **Key Vault** are minor.
- Levers if cost matters: scale-to-zero on dev, right-size the DB, sample logs, set data
  retention/archival, and use reserved capacity for the steady prod database.

## 13. Scalability considerations

- **The app scales well** — it's stateless, so Container Apps adds replicas on demand
  based on request load.
- **The database is the real limit.** Pings are write-heavy and constant. The pooling and
  indexing help; beyond that, the next moves are time-based **partitioning** of the ping
  table (and dropping/rolling up old data), **read replicas** for read traffic, or moving
  ingestion to a **queue + batched writes** if volume gets very high.
- The **in-memory rate limiter** is the one piece that doesn't scale horizontally — it
  needs a shared store (e.g. Redis) once there's more than one replica.

## 14. What I would do next with more time

In rough priority order:

1. **Write a real automated test suite** (unit + integration) so the CI gate has teeth.
2. **Fix rate limiting for scale** — per-driver keys and a shared store.
3. **Scrub the old secrets from git history** (they're already rotated).
4. **Create a least-privilege database role** for the app instead of using admin.
5. **Add richer monitoring** — the Application Insights SDK for tracing (the connection
   string is already wired in), dashboards, and defined SLOs.
6. **Plan for ping data growth** — partitioning and a retention/archival policy.
7. **Front production with a WAF**, wire up real SMS for OTP, and finish supply-chain
   hardening (pin CI actions by digest).

---

## Summary

The service went from "anyone on the internet can read driver data, impersonate a driver,
or take it down with one request" to a locked-down, self-healing service with a private,
identity-based cloud design, a gated deployment pipeline with automatic rollback, and
real operational visibility. Every change was verified against the running system, and
every decision — including the ones I deliberately *didn't* make — is written down.
