// VexarDrive - Fleet Ping Service (minimal demo backend)
// NOTE: This is a deliberately trimmed-down module extracted from a larger monorepo
// for the purposes of this assessment. Treat it as inherited legacy code.

const express = require("express");
const helmet = require("helmet");
const rateLimit = require("express-rate-limit");

const config = require("./config");
const db = require("./db");
const otp = require("./otp");
const sms = require("./sms");
const { signToken, requireAuth, requireAdmin } = require("./auth");
const { validatePing } = require("./validate");

const app = express();

// --- Security / hygiene middleware -------------------------------------
app.disable("x-powered-by"); // don't advertise the framework (API-04)
app.use(helmet()); // security headers (API-03)
app.use(express.json({ limit: "16kb" })); // explicit, tight body limit (API-05)

// Rate limiting (API-02). A generous global cap, plus a strict cap on auth
// endpoints to blunt OTP brute-force / flooding.
const globalLimiter = rateLimit({
  windowMs: 60_000,
  max: 300,
  standardHeaders: true,
  legacyHeaders: false,
});
const authLimiter = rateLimit({
  windowMs: 15 * 60_000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: "too many attempts, please try again later" },
});
app.use(globalLimiter);
app.use("/api/auth", authLimiter);

// --- Routes ------------------------------------------------------------

app.get("/", (req, res) => {
  res.send("VexarDrive Fleet Ping Service is running");
});

// Health/readiness probe (unauthenticated). Confirms the process is up AND the
// database is reachable, so an orchestrator can tell "serving" from "degraded".
app.get("/healthz", async (req, res) => {
  try {
    await db.query("SELECT 1");
    res.json({ status: "ok" });
  } catch (err) {
    res.status(503).json({ status: "degraded" });
  }
});

// Fleet vehicle ping ingestion - called very frequently by devices in the field
app.post("/api/fleet/ping", requireAuth, async (req, res) => {
  const errors = validatePing(req.body);
  if (errors.length > 0) {
    return res.status(400).json({ error: "invalid ping payload", details: errors });
  }
  const { vehicleId, lat, lng, speed, timestamp } = req.body;

  try {
    // Pooled connection; parameterized query (already was).
    await db.query(
      `INSERT INTO fleet_pings (vehicle_id, lat, lng, speed, ts) VALUES ($1, $2, $3, $4, $5)`,
      [vehicleId, lat, lng, speed, timestamp]
    );
    res.json({ status: "ok" });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "insert failed" });
  }
});

// Step 1: request an OTP. Response is identical whether or not the phone is a
// known driver, to avoid user enumeration (AUTH-01, ADR-0003).
app.post("/api/auth/request-otp", async (req, res) => {
  const { phone } = req.body;
  if (typeof phone !== "string" || phone.length === 0) {
    return res.status(400).json({ error: "phone is required" });
  }

  try {
    const { rows } = await db.query(
      `SELECT id FROM drivers WHERE phone = $1`,
      [phone]
    );

    const body = { message: "If the number is registered, a code has been sent." };

    if (rows.length > 0) {
      const code = await otp.issueCode(phone);
      // Delivery goes through the placeholder SMS module (swap for a real
      // provider in production — see sms.js).
      await sms.sendOtp(phone, code);
      if (config.env !== "production") {
        body.devCode = code; // convenience for local/testing only
      }
    }

    return res.json(body);
  } catch (err) {
    console.error(err);
    return res.status(500).json({ error: "could not process request" });
  }
});

// Step 2: verify the OTP and issue a short-lived token (AUTH-01, AUTH-05).
app.post("/api/auth/login", async (req, res) => {
  const { phone, otp: submittedOtp } = req.body;
  if (typeof phone !== "string" || typeof submittedOtp !== "string") {
    return res.status(400).json({ error: "phone and otp are required" });
  }

  try {
    const ok = await otp.verifyCode(phone, submittedOtp);
    if (!ok) {
      return res.status(401).json({ error: "invalid or expired code" });
    }

    const { rows } = await db.query(
      `SELECT id, is_admin FROM drivers WHERE phone = $1`,
      [phone]
    );
    if (rows.length === 0) {
      return res.status(401).json({ error: "invalid or expired code" });
    }

    return res.json({ token: signToken(rows[0]) });
  } catch (err) {
    console.error(err);
    return res.status(500).json({ error: "login failed" });
  }
});

// Admin endpoint to fetch all driver data — requires an authenticated admin (AUTH-04).
app.get("/api/admin/drivers", requireAuth, requireAdmin, async (req, res) => {
  try {
    const result = await db.query(
      `SELECT id, phone, name, created_at FROM drivers`
    );
    res.json(result.rows);
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "query failed" });
  }
});

// --- Error handling ----------------------------------------------------

// 404 for unmatched routes.
app.use((req, res) => {
  res.status(404).json({ error: "not found" });
});

// Catch-all error middleware (must be last, 4 args). Catches sync throws and
// anything passed to next(err); async routes also try/catch locally (NODE-02).
// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error("Unhandled route error:", err);
  if (res.headersSent) return next(err);
  res.status(500).json({ error: "internal server error" });
});

// --- Server + lifecycle ------------------------------------------------

const PORT = config.port;
const server = app.listen(PORT, () => {
  console.log(`Server listening on port ${PORT}`);
});

// Bound timeouts so a stuck client or DB can't tie up a socket forever (NODE-05).
server.requestTimeout = 30_000;
server.headersTimeout = 35_000;

// Graceful shutdown: stop accepting connections, drain the DB pool, then exit.
// Without this, deploys/scale-downs kill in-flight requests and leak connections
// (NODE-04).
let shuttingDown = false;
function shutdown(signal, exitCode = 0) {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log(`${signal} received — shutting down gracefully`);
  server.close(async () => {
    try {
      await db.pool.end();
    } catch (e) {
      console.error("Error draining DB pool:", e);
    }
    console.log("Shutdown complete");
    process.exit(exitCode);
  });
  // Hard cap so a hung close doesn't block forever.
  setTimeout(() => {
    console.error("Forced shutdown after timeout");
    process.exit(1);
  }, 10_000).unref();
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));

// Last-resort guards (NODE-01, NODE-03): log, then shut down cleanly so the
// orchestrator restarts a fresh process instead of the app limping on in an
// unknown state. Pairs with the container restart policy (DOCK-05).
process.on("unhandledRejection", (reason) => {
  console.error("Unhandled promise rejection:", reason);
  shutdown("unhandledRejection", 1);
});
process.on("uncaughtException", (err) => {
  console.error("Uncaught exception:", err);
  shutdown("uncaughtException", 1);
});

module.exports = app;
