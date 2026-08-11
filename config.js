// Centralized configuration.
//
// All secrets and environment-specific values come from the environment —
// nothing sensitive is hardcoded (see docs/ISSUES.md SEC-01..06). Every value
// also supports the "<NAME>_FILE" convention: if set, the value is read from
// that file path. This lets secrets be delivered as mounted files (Docker
// secrets / Kubernetes secrets) instead of plaintext env vars, which are more
// exposed (visible via `docker inspect`, /proc, crash dumps). See ADR-0004.
//
// Required variables are validated at startup so the process fails fast with a
// clear message instead of crashing later on first use (SEC-04).

const fs = require("fs");

// Read <NAME>_FILE (a secret file path) if present, else <NAME> from the env.
function readValue(name) {
  const filePath = process.env[`${name}_FILE`];
  if (filePath) {
    try {
      return fs.readFileSync(filePath, "utf8").trim();
    } catch (err) {
      throw new Error(`Could not read ${name}_FILE (${filePath}): ${err.message}`);
    }
  }
  return process.env[name];
}

function readInt(name, fallback) {
  const raw = process.env[name];
  if (raw === undefined || raw === "") return fallback;
  const n = Number.parseInt(raw, 10);
  if (Number.isNaN(n)) {
    throw new Error(`Environment variable ${name} must be an integer, got: "${raw}"`);
  }
  return n;
}

// Resolve everything first (honouring *_FILE), then validate together so a fresh
// environment sees ALL missing vars at once rather than one at a time.
const resolved = {
  DB_HOST: readValue("DB_HOST"),
  DB_USER: readValue("DB_USER"),
  DB_PASSWORD: readValue("DB_PASSWORD"),
  DB_NAME: readValue("DB_NAME"),
  JWT_SECRET: readValue("JWT_SECRET"),
};

const REQUIRED = ["DB_HOST", "DB_USER", "DB_PASSWORD", "DB_NAME", "JWT_SECRET"];
const missing = REQUIRED.filter((k) => !resolved[k]);
if (missing.length > 0) {
  throw new Error(
    `Missing required config: ${missing.join(", ")} ` +
      `(set each as an env var or via <NAME>_FILE). Copy .env.example to .env for local dev.`
  );
}

const config = {
  env: process.env.NODE_ENV || "development",
  port: readInt("PORT", 3000),
  db: {
    host: resolved.DB_HOST,
    port: readInt("DB_PORT", 5432),
    user: resolved.DB_USER,
    password: resolved.DB_PASSWORD,
    database: resolved.DB_NAME,
  },
  jwtSecret: resolved.JWT_SECRET,
  // Short-lived by default (was 30d). Tune per fleet operational needs.
  jwtExpiresIn: process.env.JWT_EXPIRES_IN || "1h",
  otp: {
    ttlSeconds: readInt("OTP_TTL_SECONDS", 300), // 5 minutes
    maxAttempts: readInt("OTP_MAX_ATTEMPTS", 5),
    // Server-side pepper for hashing OTP codes. Falls back to the (resolved) JWT
    // secret so no extra required var; set OTP_PEPPER / OTP_PEPPER_FILE separately
    // in production if preferred.
    pepper: readValue("OTP_PEPPER") || resolved.JWT_SECRET,
  },
};

module.exports = config;
