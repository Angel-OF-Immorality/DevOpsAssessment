# Fleet Ping Service

A Node.js/Express service that ingests vehicle location "pings" from a fleet and
handles driver authentication, backed by PostgreSQL and containerized with Docker.

> ## 📄 Read the report first
> For the full engineering write-up — approach, issues found, decisions, trade-offs,
> security, database, deployment, monitoring, cost, scalability, and next steps — see
> **[REPORT.md](REPORT.md)**.
>
> Supporting detail lives in **[docs/](docs/)**: the [decision log](docs/DECISIONS.md),
> [ADRs](docs/decisions/), [issue register](docs/ISSUES.md),
> [security model](docs/SECURITY.md), [architecture diagram](docs/ARCHITECTURE.md),
> [CI/CD](docs/CICD.md), and [operations runbook](docs/OPERATIONS.md).

## Technology stack

Node.js 22 · Express · PostgreSQL 15/16 · Docker · GitHub Actions · Terraform (Azure).

---

## Quick launch

### Option A — Docker Compose (recommended)

Runs the app (production mode) plus PostgreSQL. Requires Docker.

```bash
# 1. Create local secret files (gitignored). One-time bootstrap.
mkdir -p secrets
openssl rand -hex 16            > secrets/db_password.txt
openssl rand -base64 48 | tr -d '\n' > secrets/jwt_secret.txt
chmod 600 secrets/*.txt

# 2. Build and start the stack.
docker compose up --build -d

# 3. Apply the database schema (first run only).
docker compose exec -T db psql -U vexaradmin -d vexar_fleet < schema.sql

# 4. Verify it's healthy.
./scripts/smoke-test.sh http://localhost:3000
```

The service listens on **http://localhost:3000**. Stop it with `docker compose down`
(add `-v` to also wipe the database volume).

### Option B — Run locally with Node

Runs the app directly (development mode, so the OTP code is returned for testing).
Requires Node 22 and a PostgreSQL — the compose `db` works fine:

```bash
# 1. Start just the database and apply the schema.
docker compose up -d db
docker compose exec -T db psql -U vexaradmin -d vexar_fleet < schema.sql

# 2. Create your .env from the template and fill it in (DB_HOST=127.0.0.1).
cp .env.example .env    # then edit values

# 3. Install deps and run.
npm ci
node --env-file=.env server.js
```

> The app **fails fast** on startup if a required variable is missing — it prints
> exactly which ones. Config is documented in [.env.example](.env.example); secret
> handling is in [docs/SECURITY.md](docs/SECURITY.md).

---

## Try the API

The login flow is **two steps**: request a one-time code, then exchange it for a token.
(In development the code comes back as `devCode`; in production it's sent by SMS —
delivery is a documented placeholder.)

```bash
# Seed a test driver (admin).
docker compose exec -T db psql -U vexaradmin -d vexar_fleet \
  -c "INSERT INTO drivers (phone,name,is_admin) VALUES ('+919999000011','Asha Rao',true) ON CONFLICT (phone) DO NOTHING;"

# 1. Request an OTP (dev returns devCode; prod does not).
curl -s -X POST http://localhost:3000/api/auth/request-otp \
  -H 'Content-Type: application/json' -d '{"phone":"+919999000011"}'

# 2. Exchange the code for a 1-hour token.
curl -s -X POST http://localhost:3000/api/auth/login \
  -H 'Content-Type: application/json' -d '{"phone":"+919999000011","otp":"<devCode>"}'

# 3. Send a ping (needs the token).
curl -s -X POST http://localhost:3000/api/fleet/ping \
  -H "Authorization: Bearer <token>" -H 'Content-Type: application/json' \
  -d '{"vehicleId":"VD-001","lat":12.97,"lng":77.59,"speed":40,"timestamp":"2026-08-11T09:00:00Z"}'

# 4. Admin: list drivers (needs an admin token).
curl -s http://localhost:3000/api/admin/drivers -H "Authorization: Bearer <token>"
```

## Endpoints

| Method | Path | Auth | Purpose |
| ------ | ---- | ---- | ------- |
| GET | `/` | — | Liveness string |
| GET | `/healthz` | — | **Liveness** (process up) |
| GET | `/readyz` | — | **Readiness** (database reachable) |
| POST | `/api/auth/request-otp` | — | Request a one-time code |
| POST | `/api/auth/login` | — | Verify the code → JWT (1h) |
| POST | `/api/fleet/ping` | Bearer | Ingest a vehicle ping |
| GET | `/api/admin/drivers` | Bearer (admin) | List drivers |

See [docs/OPERATIONS.md](docs/OPERATIONS.md) for the liveness-vs-readiness distinction.

## Repository structure

```text
.
├── server.js                 # HTTP app + routes + lifecycle
├── config.js  db.js  auth.js  otp.js  sms.js  validate.js  logger.js
├── healthcheck.js            # shell-free container healthcheck
├── schema.sql                # database schema
├── Dockerfile  docker-compose.yml
├── scripts/smoke-test.sh     # health/auth checks (used by CI + CD verify)
├── .github/workflows/        # ci.yml, cd.yml, deploy-env.yml, infra.yml
├── infra/terraform/          # Azure infrastructure as code (dev/prod)
├── docs/                     # report supporting docs (ADRs, security, ops, ...)
└── REPORT.md                 # engineering report
```

## CI/CD

Pull requests run **test → security scan → build**; merges to `main` build once and
promote **dev → production** with an approval gate, verification, and automatic
rollback. Full detail in [docs/CICD.md](docs/CICD.md).

## Assessment context

This repository is part of the **VexarDrive Technologies DevOps & Cloud Infrastructure
Engineer Technical Assessment**. The work done on it is summarized in
[REPORT.md](REPORT.md) and the [docs/](docs/) folder.
