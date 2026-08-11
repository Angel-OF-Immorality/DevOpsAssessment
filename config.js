// Centralized configuration.
//
// All secrets and environment-specific values come from environment variables —
// nothing sensitive is hardcoded here (see docs/ISSUES.md SEC-01..06). Required
// variables are validated at startup so the process fails fast with a clear
// message instead of crashing later on first use (SEC-04).

function readInt(name, fallback) {
  const raw = process.env[name];
  if (raw === undefined || raw === "") return fallback;
  const n = Number.parseInt(raw, 10);
  if (Number.isNaN(n)) {
    throw new Error(`Environment variable ${name} must be an integer, got: "${raw}"`);
  }
  return n;
}

// Collect ALL missing required vars and report them together, rather than
// failing on the first one — friendlier when standing up a new environment.
const REQUIRED = ["DB_HOST", "DB_USER", "DB_PASSWORD", "DB_NAME", "JWT_SECRET"];
const missing = REQUIRED.filter((k) => !process.env[k]);
if (missing.length > 0) {
  throw new Error(
    `Missing required environment variable(s): ${missing.join(", ")}. ` +
      `Copy .env.example to .env and fill it in (see README).`
  );
}

const config = {
  env: process.env.NODE_ENV || "development",
  port: readInt("PORT", 3000),
  db: {
    host: process.env.DB_HOST,
    port: readInt("DB_PORT", 5432),
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    database: process.env.DB_NAME,
  },
  jwtSecret: process.env.JWT_SECRET,
  // Short-lived by default (was 30d). Tune per fleet operational needs.
  jwtExpiresIn: process.env.JWT_EXPIRES_IN || "1h",
  otp: {
    ttlSeconds: readInt("OTP_TTL_SECONDS", 300), // 5 minutes
    maxAttempts: readInt("OTP_MAX_ATTEMPTS", 5),
    // Server-side pepper for hashing OTP codes. Falls back to JWT_SECRET so no
    // extra required var; set OTP_PEPPER separately in production if preferred.
    pepper: process.env.OTP_PEPPER || process.env.JWT_SECRET,
  },
};

module.exports = config;
