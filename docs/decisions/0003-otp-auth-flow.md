# ADR-0003: Real OTP verification and endpoint authorization

- **Status:** Accepted
- **Date:** 2026-08-11
- **Deciders:** Candidate (VexarDrive DevOps assessment)
- **Fixes:** AUTH-01 (OTP never verified), AUTH-03 (ping open), AUTH-04 (admin open),
  AUTH-05 (30-day token)

## Context

Login accepted any `otp` and minted a 30-day token; `/api/fleet/ping` and
`/api/admin/drivers` had no auth at all. There was no OTP storage, generation, or
verification anywhere in the schema or code — so "verify the OTP" first requires a
mechanism to verify *against*.

## Decision

**Two-step OTP flow with server-side, hashed, time-limited codes:**

1. `POST /api/auth/request-otp { phone }` — if the phone belongs to a known driver,
   generate a 6-digit code (`crypto.randomInt`), store **only its HMAC-SHA256 hash**
   with a 5-minute expiry and an attempt counter, and "deliver" it. Delivery is
   **stubbed**: outside production the code is logged and returned as `devCode` so the
   flow is testable; real SMS/Twilio integration is a TODO (out of scope for this
   assessment). The response is identical whether or not the phone is registered, to
   avoid **user enumeration**.
2. `POST /api/auth/login { phone, otp }` — look up the latest live code for the phone,
   enforce expiry and a max-attempts cap, compare with a **constant-time** check, and
   on success consume the code (single-use) and issue a JWT.

**Token:** short-lived, configurable via `JWT_EXPIRES_IN` (default **1h**, down from
30 days), carrying `{ driverId, isAdmin }`.

**Authorization middleware:**
- `requireAuth` — validates the `Bearer` token; used on `/api/fleet/ping`.
- `requireAdmin` — additionally requires `isAdmin`; used on `/api/admin/*`. A minimal
  `is_admin` boolean is added to `drivers` (any authenticated driver must **not** be
  able to dump every driver's PII).

## Alternatives considered / not chosen

- **bcrypt/argon2 for the OTP hash** — rejected: adds a native dependency for a
  6-digit, 5-minute secret. HMAC-SHA256 with a server-side pepper + short expiry +
  attempt cap is proportionate. (Passwords would be different — but there are none.)
- **Refresh tokens / rotation / device sessions** — deferred (AUTH-05). Short TTL now;
  a refresh mechanism is a larger, separate piece.
- **Full RBAC / admin users table** — deferred. A single `is_admin` flag is the
  minimal control that closes the PII-dump hole without inventing a role system.
- **OTP delivery via a real SMS provider** — out of scope; stubbed with a clear TODO.

## Consequences

- **+** Auth is actually enforced end-to-end; tokens expire in an hour; the admin PII
  endpoint requires an admin.
- **+** The OTP request path is enumeration-resistant and rate-limitable (rate limiting
  itself lands in `fix/api-hygiene`).
- **−** Clients must adopt the two-step flow; a real SMS integration is still required
  before production. Both are documented.
