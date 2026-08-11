# ADR-0007: Observability & operations

- **Status:** Accepted
- **Date:** 2026-08-11
- **Deciders:** Candidate (VexarDrive DevOps assessment — Step 7: Operations)
- **Detail:** [`docs/OPERATIONS.md`](../OPERATIONS.md)

## Context

Running the service in production needs first-class health signalling, logs that can be
queried and correlated, and a defined set of metrics/alerts. The app previously logged
plain strings via `console.*` and had a single `/healthz` that checked the database —
conflating liveness with readiness.

## Decisions

1. **Separate liveness and readiness endpoints.** `GET /healthz` is **liveness**
   (process up, no dependency checks); `GET /readyz` is **readiness** (checks the DB). A
   liveness probe must not depend on the DB, or a DB blip would restart-storm every
   replica. Container `HEALTHCHECK` + ACA liveness use `/healthz`; ACA readiness uses
   `/readyz`.
2. **Structured JSON-lines logging** ([`logger.js`](../logger.js)) to stdout/stderr, with
   a per-request **correlation id** (`requestId`, honouring/echoing `x-request-id`) and a
   one-line request log (method/path/status/durationMs). Container Apps ships stdout to
   Log Analytics, so fields are queryable without parse rules. Secrets/bodies are never
   logged.
3. **Metrics/alerts via Azure Monitor**, derived from structured logs + Container Apps +
   PostgreSQL + Key Vault metrics. A defined alert set (availability, DB/readiness, crash
   loop, latency, saturation, DB connections/storage, auth abuse, KV failures, fleet
   silence) with what/condition/why each — see OPERATIONS.md.
4. **A troubleshooting runbook** keyed off the alert → dashboard → logs-by-requestId →
   dependency-metrics flow.

## Alternatives considered

- **Application Insights SDK** (distributed tracing/dependency maps) — deferred; stdout
  JSON → Log Analytics covers logs/metrics now, and the connection string is already
  wired in for a later add.
- **A logging library (pino/winston)** — a ~30-line dependency-free logger is sufficient
  for this service and avoids another dependency; swap in pino if needs grow.
- **Keep the single DB-checking `/healthz`** — rejected; it risks restart loops and can't
  distinguish "process broken" from "dependency down".

## Consequences

- **+** Correct restart-vs-drain semantics (verified: DB down → `/healthz` 200, `/readyz`
  503, no crash loop); queryable, correlatable logs; an actionable alert catalogue and
  runbook.
- **−** The ping path logs every request (add sampling if volume/cost warrants); custom
  metrics come from logs until the App Insights SDK is added. Both noted in OPERATIONS.md.
