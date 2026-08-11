# Operations & Troubleshooting

How to run and troubleshoot the Fleet Ping Service in production: health/readiness
endpoints, structured logging, the metrics/logs/alerts that matter, and a
troubleshooting runbook.

Context: the service runs on Azure Container Apps (auto-scaling replicas behind a
managed HTTPS ingress) against a private PostgreSQL Flexible Server, with logs and
metrics in Log Analytics / Application Insights (see [ARCHITECTURE.md](ARCHITECTURE.md),
[infra/terraform](../infra/terraform/)).

## Health & readiness endpoints

The service exposes **two distinct, unauthenticated probe endpoints** — the
distinction is operationally important:

| Endpoint | Meaning | Checks | On failure the orchestrator… | Used by |
| -------- | ------- | ------ | ---------------------------- | ------- |
| `GET /healthz` | **Liveness** — is the process up? | none (returns `{"status":"ok"}`) | **restarts** the replica | container `HEALTHCHECK`, ACA liveness probe |
| `GET /readyz` | **Readiness** — can it serve now? | database (`SELECT 1`) | **drains** the replica from rotation (no restart) | ACA readiness probe, CD verify |

Why separate: a **liveness probe must not depend on the database**. If it did, a brief
DB blip would fail liveness and trigger a **restart storm** across all replicas while
the DB is already struggling. Instead, liveness stays green (the process is fine) and
readiness turns red (stop sending it traffic until the DB recovers).

**Verified behaviour** (DB stopped): `/healthz` → `200`, `/readyz` → `503`, and the
container keeps running rather than crash-looping; when the DB returns, `/readyz`
recovers to `200`.

## Structured application logging

The app logs **one JSON object per line** to stdout/stderr ([`logger.js`](../logger.js)).
Container Apps forwards stdout to Log Analytics, so fields are queryable without parsing
rules. Example lines:

```json
{"ts":"2026-08-11T10:28:21.944Z","level":"info","msg":"server started","service":"fleet-ping","env":"production","port":3000}
{"ts":"2026-08-11T10:28:28.462Z","level":"info","msg":"request","service":"fleet-ping","env":"production","requestId":"cc6d…","method":"POST","path":"/api/fleet/ping","status":401,"durationMs":0}
{"ts":"2026-08-11T10:28:47.221Z","level":"warn","msg":"readiness check failed","service":"fleet-ping","env":"production","requestId":"666d…","err":"getaddrinfo ENOTFOUND db"}
```

- **Correlation id:** every request gets a `requestId` (honouring an inbound
  `x-request-id`, and echoed back in the response header) so a client report can be
  traced to exact log lines.
- **Request log:** method, path, status, `durationMs` per completed request (probe
  endpoints excluded to avoid noise).
- **Levels:** `debug|info|warn|error` via `LOG_LEVEL` (default `info`); `warn`/`error`
  go to stderr.
- **Never logged:** secrets, tokens, OTP codes (prod), or request bodies.

Example Log Analytics (KQL) queries once shipped:

```kql
// Error rate by path over the last hour
ContainerAppConsoleLogs_CL
| extend d = parse_json(Log_s)
| where d.msg == "request"
| summarize total=count(), errors=countif(toint(d.status) >= 500) by tostring(d.path)
| extend error_pct = 100.0 * errors / total

// Trace one request end-to-end
ContainerAppConsoleLogs_CL
| extend d = parse_json(Log_s)
| where d.requestId == "cc6d..."
```

## Metrics that matter

| Source | Metric | Why |
| ------ | ------ | --- |
| App (logs/App Insights) | request rate, **5xx error rate**, **latency p50/p95/p99** (`durationMs`) | primary health & UX signals |
| App | ping ingestion rate (`/api/fleet/ping` volume) | the service's core job; a drop is a business-level red flag |
| App | auth signals: `401` on login, `429` on `/api/auth/*` | brute-force / abuse detection |
| Container Apps | replica count, CPU %, memory %, **restart count** | scaling headroom and crash detection |
| PostgreSQL | active connections vs max, CPU %, **storage used %**, query latency | DB is the hard dependency; `fleet_pings` grows continuously |
| Key Vault | secret request failures / 403s (diagnostics) | secret-access failures → outage on next restart |
| Ingress/platform | TLS cert validity, ingress 5xx | edge availability |

## Alerts

The alerts I'd configure (Azure Monitor). **Major alerts** first, each with *what /
condition / why*.

### Major

**1. Service availability (5xx spike)**
- **What:** ratio of HTTP 5xx to total requests at the ingress / from request logs.
- **Condition:** 5xx > 5% of requests over 5 min (or availability < 99.5%).
- **Why:** devices can't record pings and drivers can't log in — direct, customer-facing
  outage. The catch-all signal that something is broken.

**2. Database unreachable / readiness failing**
- **What:** readiness (`/readyz`) status across replicas + `readiness check failed` logs
  + PostgreSQL "availability" metric.
- **Condition:** any replica not-ready > 2 min, or DB availability < 100%.
- **Why:** PostgreSQL is the hard dependency; if it's down the service can't function.
  Isolating this (vs liveness) tells you it's the DB, not the app.

**3. Crash loop / restart spike**
- **What:** Container Apps replica **restart count**.
- **Condition:** > 3 restarts in 10 min.
- **Why:** signals an unrecoverable fault — a bad deploy, OOM, or repeated uncaught
  exception tripping the liveness probe. Left alone it's a full or partial outage; it
  should also trigger a rollback review.

**4. Elevated latency**
- **What:** request duration **p95** (from `durationMs` / App Insights).
- **Condition:** p95 > 1s for 10 min.
- **Why:** pings should be sub-second; rising latency backs up device send-queues and is
  the earliest warning of DB/connection-pool pressure before it becomes 5xx.

**5. Compute saturation (can't scale)**
- **What:** CPU %, memory %, and **current vs max replicas**.
- **Condition:** replicas at max AND CPU > 80% for 10 min.
- **Why:** at max replicas there's no headroom left — latency and errors are imminent.
  Time to raise the ceiling or investigate a load spike/inefficiency.

**6. Database connection saturation**
- **What:** active connections vs the server's max (pool acquisition waits).
- **Condition:** connections > 80% of max for 5 min.
- **Why:** once connections are exhausted, requests can't get one and fail with 5xx.
  Points to pool tuning, a leak, or an undersized DB SKU.

**7. Database storage nearing full**
- **What:** PostgreSQL storage used %.
- **Condition:** > 85%.
- **Why:** `fleet_pings` grows continuously; a full volume makes the DB read-only /
  unavailable. Needs auto-grow, a retention/archival policy, or a larger disk — with
  lead time, not at 100%.

### Secondary

**8. Auth abuse (OTP brute-force)**
- **What:** rate of `401` on `/api/auth/login` and `429` on `/api/auth/*`.
- **Condition:** failed logins / 429s spike well above baseline (e.g. > 100 / 5 min,
  concentrated on few IPs).
- **Why:** indicates credential-stuffing / brute-force (or a misbehaving client). The
  rate limiter blunts it, but a sustained spike warrants investigation / IP blocking.

**9. Key Vault access failures**
- **What:** Key Vault `403`/failure count (diagnostics) and app secret-fetch errors.
- **Condition:** any managed-identity read failure.
- **Why:** a role/identity misconfiguration or KV outage means the app can't load secrets
  on its next start → a latent outage waiting for the next restart/deploy.

**10. Fleet silence (business signal)**
- **What:** ping ingestion rate.
- **Condition:** ingestion drops > 50% below the expected baseline for 15 min during
  active hours.
- **Why:** catches problems that don't show as 5xx — a client/network-wide issue, a DNS
  or ingress problem, or devices dropping off. Receiving pings *is* the product.

## Troubleshooting runbook

General approach: **alert → dashboard → logs (by `requestId`/time) → metrics for the
suspected dependency → act**. Correlate client reports via the `x-request-id` header.

| Symptom | Look at | Likely cause | Action |
| ------- | ------- | ------------ | ------ |
| 5xx spike | request logs (`msg="request"`, status≥500) + `error`/`unhandled route error` lines | app bug from a recent deploy, or DB errors | check `/readyz`; if app-side, **roll back** (CD keeps the prior image); if DB-side, see below |
| `/readyz` failing, `/healthz` OK | `readiness check failed` logs, PostgreSQL metrics | DB down, connection exhaustion, network/private-DNS issue | check DB availability + connections; failover/scale DB; verify VNet/private endpoint |
| High latency | latency p95, DB query latency, connection count | pool saturation, slow queries, undersized DB | scale replicas/DB; add indexes; check for a hot query |
| Crash loop | container logs just before restart, `uncaught exception`/`unhandled rejection`, exit codes | bad deploy, OOM, missing config/secret | roll back; check memory limit; verify env/secret wiring; confirm required vars present |
| Startup fails immediately | first log lines | missing required env/secret (fail-fast names it), image/config drift | fix the named var / Key Vault secret / role assignment |
| Image won't pull | Container Apps system logs | AcrPull role missing, wrong tag/digest | verify managed-identity AcrPull; confirm the SHA tag exists in ACR |
| "secret not found / denied" | Key Vault diagnostics | identity lacks Secrets User, KV network/PE misconfig | grant the role; check KV private endpoint/DNS |
| Clients report 429 | `429` counts on `/api/auth/*` | rate limit doing its job, or a too-tight limit / shared NAT | confirm it's abuse; if legitimate, tune the limiter (per-driver key — noted below) |

## Operational procedures

- **Deploy / rollback:** via CD ([CICD.md](CICD.md)) — build once, promote dev→prod with
  approval; failed verify auto-rolls-back to the prior image. Manual rollback = redeploy a
  known-good SHA.
- **Scaling:** adjust `app_min_replicas`/`app_max_replicas`/`app_scale_concurrent_requests`
  (Terraform) or the DB SKU per environment.
- **Secret rotation:** update the value in Key Vault; the app picks up the new version on
  the next revision/restart ([SECURITY.md](SECURITY.md)).
- **Data growth:** apply a retention/archival policy to `fleet_pings` (partition by time
  and drop/rollup old partitions) before storage pressure — tracked as an extension point.

## Known operational gaps (tracked)

- **Metrics beyond logs:** custom app metrics currently derive from structured logs +
  Container Apps platform metrics. Adding the Application Insights SDK (distributed
  tracing, dependency maps) is a natural enhancement — the connection string is already
  wired into the app's env by Terraform.
- **Rate-limit keying:** in-memory + per-IP today; per-driver keying and a shared store
  (Redis) are needed for multi-replica correctness at scale (see [ISSUES.md](ISSUES.md)).
- **Log sampling:** the high-frequency ping path logs every request; add sampling if
  volume/cost warrants.
