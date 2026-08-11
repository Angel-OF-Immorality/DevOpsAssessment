// VexarDrive - Fleet Ping Service (minimal demo backend)
// NOTE: This is a deliberately trimmed-down module extracted from a larger monorepo
// for the purposes of this assessment. Treat it as inherited legacy code.

const express = require("express");

const config = require("./config");
const db = require("./db");
const otp = require("./otp");
const { signToken, requireAuth, requireAdmin } = require("./auth");

const app = express();
app.use(express.json());

// --- Routes ------------------------------------------------------------

app.get("/", (req, res) => {
  res.send("VexarDrive Fleet Ping Service is running");
});

// Fleet vehicle ping ingestion - called very frequently by devices in the field
app.post("/api/fleet/ping", requireAuth, async (req, res) => {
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
      // Delivery is stubbed. In production, send via SMS and never log/return it.
      if (config.env !== "production") {
        console.log(`[dev] OTP for ${phone}: ${code}`);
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

const PORT = config.port;
app.listen(PORT, () => {
  console.log(`Server listening on port ${PORT}`);
});

module.exports = app;
