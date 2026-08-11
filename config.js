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
  port: readInt("PORT", 3000),
  db: {
    host: process.env.DB_HOST,
    port: readInt("DB_PORT", 5432),
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    database: process.env.DB_NAME,
  },
  jwtSecret: process.env.JWT_SECRET,
};

module.exports = config;
