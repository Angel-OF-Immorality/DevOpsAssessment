# Baseline Behavior — Evidence Capture

Captured **before any code changes**, per the assessment brief ("confirm baseline
behavior before you change anything"). Environment: `docker compose up --build` on
Docker 29.7.2 / Compose v5.3.1, macOS (Apple Silicon).

> Note on method: the application code hardcodes the DB host to
> `vexar-pg-prod.postgres.database.azure.com` (a **fictional** host — confirmed
> `NXDOMAIN`, see [I-01](../ISSUES.md)). It never reads DB config from the
> environment, so the `db` service defined in `docker-compose.yml` is **never used
> by the app**. To exercise the application logic against a real database, a
> byte-for-byte copy of `server.js` was run in an isolated scratchpad with **only**
> the DB `host` redirected to the local compose Postgres (`127.0.0.1`) and the port
> changed — the vulnerable logic itself was left untouched. Findings below note
> which harness produced them.

## Endpoint inventory (from `server.js`)

| Method | Path                   | Auth?     | Purpose                        |
| ------ | ---------------------- | --------- | ------------------------------ |
| GET    | `/`                    | none      | Liveness string                |
| POST   | `/api/fleet/ping`      | **none**  | Ingest a vehicle location ping |
| POST   | `/api/auth/login`      | n/a       | Driver login → JWT             |
| GET    | `/api/admin/drivers`   | **none**  | Dump ALL driver rows           |

## Results

### 1. `GET /` — works
```
HTTP/1.1 200 OK
X-Powered-By: Express          <-- framework fingerprint leaked
VexarDrive Fleet Ping Service is running
```

### 2. `POST /api/fleet/ping` — 500 against the hardcoded prod host
Against the real (unreachable) prod host, the route's `try/catch/finally` catches
the `ENOTFOUND` and returns a clean 500. The process **survives** because this one
route has error handling.
```
HTTP/1.1 500 Internal Server Error
{"error":"insert failed"}
```
Against the local DB (PoC harness) with a valid payload → `{"status":"ok"}` and a
row is inserted.

### 3. `POST /api/auth/login` — CRASHES THE PROCESS (default docker run)
```
curl: (52) Empty reply from server
```
App log:
```
Error: getaddrinfo ENOTFOUND vexar-pg-prod.postgres.database.azure.com
node:internal/process/promises:324
    triggerUncaughtException(err, true /* fromPromise */);
Node.js v26.7.0        <-- process exits
```
The login route has **no `try/catch`**, so `await client.connect()` rejecting
becomes an **unhandled promise rejection** → Node exits. `docker-compose.yml` has
**no `restart:` policy**, so the `app` container is gone from `docker compose ps`
afterwards — a single unauthenticated request is a full denial of service.

### 4. `GET /api/admin/drivers` — connection reset (process already dead)
```
curl: (56) Recv failure: Connection reset by peer
```
Same missing-`try/catch` crash path as login. Against the local DB (PoC), it
returns **all driver rows with PII and no authentication** (see below).

## Application-logic findings proven against a real DB (PoC harness)

### OTP is never verified (auth bypass)
The `otp` field in the request body is read but **never checked**. Any of these
returns a valid 30-day JWT:
```
{"phone":"+919999000011","otp":"123456"}        -> {"token":"eyJ..."}   (looks legit)
{"phone":"+919999000011","otp":"000000-WRONG"}  -> {"token":"eyJ..."}   (wrong OTP)
{"phone":"+919999000011"}                        -> {"token":"eyJ..."}   (no OTP field)
```

### SQL injection in login (auth bypass + data exfiltration)
`phone` is concatenated into the query string. No valid phone required:
```
{"phone":"' OR '1'='1","otp":"x"}   -> {"token":"eyJ..."}   (token for first driver row)
{"phone":"zzz' UNION SELECT id, phone, name, created_at FROM drivers --","otp":"x"}
                                     -> {"token":"eyJ..."}   (injection executes cleanly)
```
The pg simple-query protocol used here also permits **stacked statements**
(`; DROP TABLE ...`), so this is exploitable beyond read — not demonstrated
destructively by choice.

### Unauthenticated admin PII dump
```
GET /api/admin/drivers   (no Authorization header)
[{"id":1,"phone":"+919999000011","name":"Asha Rao","created_at":"..."},
 {"id":2,"phone":"+919999000022","name":"Vikram Singh","created_at":"..."}]
```

### JWT decode
```
header:  {"alg":"HS256","typ":"JWT"}
payload: {"driverId":1,"iat":1786431495,"exp":1789023495}   -> lifetime = 30.0 days
```
Signed with the hardcoded secret `vexar-super-secret-key-2024`. HS256 + known
secret = anyone can forge a token for any `driverId`.

### Body size limit
A ~2 MB JSON body returned **HTTP 413**, so Express's **default** `express.json()`
100 kb limit is in effect. It is not explicitly configured, but it is not absent.
(No per-route or lower limit on the high-frequency ping endpoint.)

### Security headers / CORS
No `helmet`-style headers (`X-Content-Type-Options`, `Strict-Transport-Security`,
etc.). `X-Powered-By: Express` is present (fingerprint). No `cors` middleware — so
cross-origin browser calls fail closed by default (acceptable, but undocumented).
