# ADR-0004: Production containerization

- **Status:** Accepted
- **Date:** 2026-08-11
- **Deciders:** Candidate (VexarDrive DevOps assessment — Step 2: Containerization)

## Context

The service must run reliably and securely as a **production** container, not merely
build and run. The brief calls out seven areas: image size & build efficiency, runtime
security, dependency installation, environment configuration, secret handling, container
health, and startup/shutdown behavior. This ADR records the choices and trade-offs; the
per-area mapping and verification live in [../CONTAINERIZATION.md](../CONTAINERIZATION.md).

## Decisions

1. **Multi-stage build, distroless runtime.** A `deps` stage on `node:22-bookworm-slim`
   (has npm) installs production deps; the runtime stage is
   `gcr.io/distroless/nodejs22-debian12` — **no shell, no package manager, no busybox**.
   Both bases are **pinned by digest**. Result: ~219 MB image with a minimal attack
   surface.
2. **Non-root by UID.** Distroless defaults to root, so the image sets `USER 65532:65532`
   (the `nonroot` user). Numeric UID works even where `/etc/passwd` name lookup doesn't
   (e.g. Kubernetes `runAsNonRoot`).
3. **Reproducible, hardened dependency install.** `npm ci --omit=dev` from the committed
   lockfile, with `--ignore-scripts` (no package lifecycle scripts run — supply-chain
   hardening; our deps need none) and a BuildKit `--mount=type=cache` for the npm store.
4. **Config from environment, secrets from files.** `config.js` reads every value from
   env, and additionally supports the `<NAME>_FILE` convention. Compose delivers
   `DB_PASSWORD` and `JWT_SECRET` as **file-based Docker secrets** mounted at
   `/run/secrets/*`; Postgres uses `POSTGRES_PASSWORD_FILE`. File secrets avoid the
   exposure of plaintext env vars (`docker inspect`, `/proc/<pid>/environ`, crash dumps).
5. **Health as readiness.** A `/healthz` route checks DB reachability; a shell-free
   `healthcheck.js` (exec-form `HEALTHCHECK`, required by distroless) drives the
   container healthcheck. Compose gates app startup on `db` being healthy.
6. **Runtime hardening at the orchestration layer.** `read_only` root filesystem +
   `tmpfs /tmp`, `cap_drop: ALL`, `no-new-privileges`, `init: true` (tini for signal
   forwarding + zombie reaping), CPU/memory limits, and log rotation.
7. **Deterministic lifecycle.** App handles `SIGTERM`/`SIGINT` (graceful drain of the
   pg pool, 10 s hard cap); compose sets `stop_grace_period: 15s` and
   `restart: unless-stopped`.

## Alternatives considered / not chosen

- **Alpine runtime** — smaller, but musl libc risks subtle incompatibilities with native
  modules and is harder to reason about than distroless for a security-first posture.
  Distroless gives a comparable size with a much smaller attack surface.
- **Plaintext env-var secrets** — simplest, but exposed via inspect/proc. Kept as a
  supported fallback (managed platforms like Azure Container Apps inject secrets as env
  vars) while defaulting to files locally. Supporting **both** is deliberate.
- **DB-less liveness healthcheck** — considered; chose a readiness check (`SELECT 1`) so
  a load balancer can distinguish "serving" from "degraded". In plain Compose an
  unhealthy status is informational (no restart storm); in an orchestrator it gates
  traffic.
- **tini in the image (`ENTRYPOINT tini`)** — distroless ships no init, so instead of
  baking one in we use Compose `init: true`, which is cleaner and orchestrator-portable.

## Consequences

- **+** Small, minimal-surface, non-root, read-only, capability-stripped runtime with
  file-based secrets, real readiness, and graceful lifecycle — all verified.
- **−** Distroless has **no shell**, so `docker exec` debugging needs an ephemeral
  debug/sidecar image. Accepted trade-off for production; documented in CONTAINERIZATION.md.
- **−** A fresh clone must create `./secrets/*` before `docker compose up` (they're
  gitignored). Bootstrap commands are documented.
