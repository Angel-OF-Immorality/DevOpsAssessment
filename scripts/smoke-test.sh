#!/usr/bin/env bash
#
# Smoke test for the Fleet Ping Service. Used in two places in the pipeline:
#   - CI "Test": against the docker compose stack (integration).
#   - CD "Verify": against a freshly-deployed environment's URL.
#
# It only asserts things that hold in production mode (no dev-only OTP code), so
# the same script is safe against a live deployment: the app is up, the database
# is reachable (/healthz), auth is enforced, and the auth endpoint is wired.
#
# Usage:  scripts/smoke-test.sh [BASE_URL]
#         BASE_URL=https://app.example.com scripts/smoke-test.sh
set -euo pipefail

BASE_URL="${1:-${BASE_URL:-http://localhost:3000}}"
RETRIES="${RETRIES:-30}"
SLEEP_SECONDS="${SLEEP_SECONDS:-2}"

pass=0
fail=0

http_code() { curl -sS -m 10 -o /dev/null -w "%{http_code}" "$@"; }

check() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$actual" = "$expected" ]; then
    echo "  ✓ ${desc} (${actual})"
    pass=$((pass + 1))
  else
    echo "  ✗ ${desc}: expected ${expected}, got ${actual}"
    fail=$((fail + 1))
  fi
}

echo "Smoke test against ${BASE_URL}"

# 1) Wait for readiness (DB-backed /readyz).
echo "Waiting for /readyz to report ready ..."
ready=""
for _ in $(seq 1 "${RETRIES}"); do
  if [ "$(http_code "${BASE_URL}/readyz")" = "200" ]; then
    ready="yes"
    break
  fi
  sleep "${SLEEP_SECONDS}"
done
if [ -z "${ready}" ]; then
  echo "  ✗ service did not become ready within $((RETRIES * SLEEP_SECONDS))s"
  exit 1
fi

# 2) Assertions.
check "GET / returns 200" \
  200 "$(http_code "${BASE_URL}/")"

check "GET /healthz returns 200 (liveness)" \
  200 "$(http_code "${BASE_URL}/healthz")"

check "GET /readyz returns 200 (readiness, DB reachable)" \
  200 "$(http_code "${BASE_URL}/readyz")"

check "POST /api/fleet/ping without a token is rejected (401)" \
  401 "$(http_code -X POST "${BASE_URL}/api/fleet/ping" -H 'Content-Type: application/json' -d '{}')"

check "GET /api/admin/drivers without a token is rejected (401)" \
  401 "$(http_code "${BASE_URL}/api/admin/drivers")"

check "POST /api/auth/request-otp is reachable (200)" \
  200 "$(http_code -X POST "${BASE_URL}/api/auth/request-otp" -H 'Content-Type: application/json' -d '{"phone":"+910000000000"}')"

echo "-------------------------------------"
echo "Passed: ${pass}  Failed: ${fail}"
[ "${fail}" -eq 0 ]
