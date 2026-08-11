# Containerization

How the Fleet Ping Service is packaged to run **reliably and securely in production**.
Decisions and trade-offs are in [ADR-0004](decisions/0004-production-container.md); this
doc maps the brief's seven areas to what was done and how it was verified.

Artifacts: [`Dockerfile`](../Dockerfile), [`docker-compose.yml`](../docker-compose.yml),
[`healthcheck.js`](../healthcheck.js), [`config.js`](../config.js), [`.dockerignore`](../.dockerignore).

## Quick start

```bash
# 1) Create local secret files (gitignored) — one-time bootstrap.
mkdir -p secrets
node -e "console.log('localdev_'+require('crypto').randomBytes(12).toString('hex'))" > secrets/db_password.txt
node -e "console.log(require('crypto').randomBytes(48).toString('base64url'))"        > secrets/jwt_secret.txt
chmod 600 secrets/*.txt

# 2) Build + run.
docker compose up --build -d

# 3) Apply schema (first run).
docker compose exec -T db psql -U vexaradmin -d vexar_fleet < schema.sql
```

The app listens on `:3000`; `GET /healthz` is liveness and `GET /readyz` is readiness
(see [OPERATIONS.md](OPERATIONS.md)).

## The seven areas

### 1. Image size & build efficiency
- **Multi-stage build**: a `deps` stage (full Node, has npm) installs dependencies; the
  runtime stage carries only `node_modules` + source. Build tooling and the npm cache
  never reach the final image.
- **Distroless runtime** (`gcr.io/distroless/nodejs22-debian12`) → **~219 MB**.
- **BuildKit cache mount** (`--mount=type=cache,target=/root/.npm`) speeds rebuilds.
- **Layer ordering**: manifests copied before `npm ci` so the deps layer caches unless
  `package*.json` changes.
- *Verify*: `docker images vexar-fleet-ping:local` → ~219 MB.

### 2. Runtime security
- **Non-root**: `USER 65532:65532` (distroless defaults to root). *Verify*:
  `docker top <cid>` → USER `65532`.
- **Distroless** = no shell / package manager / busybox → minimal attack surface.
- **Read-only root filesystem** + `tmpfs /tmp`. *Verify*: a write to `/app` fails `EROFS`.
- **All capabilities dropped** (`cap_drop: ALL`) and **`no-new-privileges`**.
- **Digest-pinned** base images (immutable, reproducible).
- *Verify*: `docker inspect` → `ReadonlyRootfs: true`, `CapDrop: [ALL]`,
  `SecurityOpt: [no-new-privileges:true]`.

### 3. Dependency installation
- **`npm ci --omit=dev`** from the committed `package-lock.json` → reproducible,
  production-only.
- **`--ignore-scripts`**: package lifecycle scripts don't execute (supply-chain
  hardening; our deps need none).
- The CI pipeline additionally runs `npm audit --audit-level=high` as a merge gate.

### 4. Environment configuration
- Twelve-factor: **all config from the environment** via [`config.js`](../config.js),
  which **fails fast** at startup listing any missing required vars.
- `NODE_ENV=production` set in the image; non-secret topology (`DB_HOST=db`, etc.) set in
  compose.

### 5. Secret handling
- Secrets are **never** in the image or in git. `config.js` supports the **`<NAME>_FILE`**
  convention; compose delivers `DB_PASSWORD` and `JWT_SECRET` as **file-based Docker
  secrets** at `/run/secrets/*`, and Postgres uses `POSTGRES_PASSWORD_FILE` (same file).
- File secrets avoid plaintext-env exposure (`docker inspect`, `/proc/<pid>/environ`,
  crash dumps). Env-var secrets remain supported for platforms that inject them that way
  (e.g. Azure Container Apps).
- *Verify*: container env shows only `*_FILE` paths; `/run/secrets/db_password` is absent
  from the image and present only at runtime.

### 6. Container health
- **`/healthz`** (liveness, no deps) and **`/readyz`** (readiness, `SELECT 1`) — the
  container `HEALTHCHECK` uses liveness; ACA uses both (see [OPERATIONS.md](OPERATIONS.md)).
- **`healthcheck.js`** is shell-free (distroless has no `/bin/sh`) and wired via an
  exec-form `HEALTHCHECK`.
- Compose gates the app on `db` via `depends_on: condition: service_healthy`.
- *Verify*: `docker compose ps` → app `(healthy)`; `curl /healthz` → `{"status":"ok"}`.

### 7. Startup & shutdown behavior
- **`init: true`** runs the process under tini (PID 1): forwards signals, reaps zombies.
- App traps **`SIGTERM`/`SIGINT`** → stops accepting connections, drains the pg pool,
  exits (10 s hard cap). Compose `stop_grace_period: 15s`.
- **`restart: unless-stopped`** auto-recovers a crashed process.
- *Verify*: `docker compose stop app` drains in ~1 s with
  `SIGTERM received — shutting down gracefully` → `Shutdown complete`.

## Operational note
Because the runtime is distroless (no shell), debug with an ephemeral sidecar rather than
`docker exec … sh`, e.g.:
```bash
docker run --rm -it --pid container:<cid> --network container:<cid> nicolaka/netshoot
```
