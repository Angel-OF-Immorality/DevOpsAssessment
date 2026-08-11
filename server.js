// VexarDrive - Fleet Ping Service (minimal demo backend)
// NOTE: This is a deliberately trimmed-down module extracted from a larger monorepo
// for the purposes of this assessment. Treat it as inherited legacy code.

const express = require("express");
const helmet = require("helmet");
const rateLimit = require("express-rate-limit");
const { randomUUID } = require("crypto");

const config = require("./config");
const db = require("./db");
const otp = require("./otp");
const sms = require("./sms");
const logger = require("./logger");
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

// --- Request logging ---------------------------------------------------
// Attach a correlation id (honouring an inbound x-request-id) and log one
// structured line per completed request. Probe endpoints are skipped to avoid
// flooding logs; request bodies are never logged (they can contain secrets).
app.use((req, res, next) => {
  req.id = req.headers["x-request-id"] || randomUUID();
  res.setHeader("x-request-id", req.id);
  if (req.path === "/healthz" || req.path === "/readyz") return next();

  const start = process.hrtime.bigint();
  res.on("finish", () => {
    const durationMs = Math.round(Number(process.hrtime.bigint() - start) / 1e6);
    logger.info("request", {
      requestId: req.id,
      method: req.method,
      path: req.path,
      status: res.statusCode,
      durationMs,
    });
  });
  next();
});

// --- Routes ------------------------------------------------------------

app.get("/", (req, res) => {
  res.send("VexarDrive Fleet Ping Service is running");
});

// Liveness (unauthenticated): is the process up and serving? Deliberately does
// NO dependency checks — a failing liveness probe means "restart me", so it must
// not fail just because the database is briefly unavailable.
app.get("/healthz", (req, res) => {
  res.json({ status: "ok" });
});

// Readiness (unauthenticated): can the process serve traffic right now? Checks
// the database. A failing readiness probe means "stop routing traffic to me",
// not "restart me" — so a DB blip drains this replica instead of crash-looping.
app.get("/readyz", async (req, res) => {
  try {
    await db.query("SELECT 1");
    res.json({ status: "ready" });
  } catch (err) {
    logger.warn("readiness check failed", { requestId: req.id, err: err.message });
    res.status(503).json({ status: "not-ready" });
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
    logger.error("request handler error", { requestId: req.id, err: err.message });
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
    logger.error("request handler error", { requestId: req.id, err: err.message });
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
    logger.error("request handler error", { requestId: req.id, err: err.message });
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
    logger.error("request handler error", { requestId: req.id, err: err.message });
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
  logger.error("unhandled route error", { requestId: req.id, err: err.message, stack: err.stack });
  if (res.headersSent) return next(err);
  res.status(500).json({ error: "internal server error" });
});

// --- Server + lifecycle ------------------------------------------------

const PORT = config.port;
const server = app.listen(PORT, () => {
  logger.info("server started", { port: PORT });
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
  logger.info("shutting down gracefully", { signal });
  server.close(async () => {
    try {
      await db.pool.end();
    } catch (e) {
      logger.error("error draining db pool", { err: e.message });
    }
    logger.info("shutdown complete");
    process.exit(exitCode);
  });
  // Hard cap so a hung close doesn't block forever.
  setTimeout(() => {
    logger.error("forced shutdown after timeout");
    process.exit(1);
  }, 10_000).unref();
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));

// Last-resort guards (NODE-01, NODE-03): log, then shut down cleanly so the
// orchestrator restarts a fresh process instead of the app limping on in an
// unknown state. Pairs with the container restart policy (DOCK-05).
process.on("unhandledRejection", (reason) => {
  logger.error("unhandled promise rejection", { reason: String(reason) });
  shutdown("unhandledRejection", 1);
});
process.on("uncaughtException", (err) => {
  logger.error("uncaught exception", { err: err.message, stack: err.stack });
  shutdown("uncaughtException", 1);
});

module.exports = app;
