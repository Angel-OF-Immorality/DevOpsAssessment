// VexarDrive - Fleet Ping Service (minimal demo backend)
// NOTE: This is a deliberately trimmed-down module extracted from a larger monorepo
// for the purposes of this assessment. Treat it as inherited legacy code.

const express = require("express");
const jwt = require("jsonwebtoken");

const config = require("./config");
const db = require("./db");

const app = express();
app.use(express.json());

// --- Auth --------------------------------------------------------------
const JWT_SECRET = config.jwtSecret;

// --- Routes ------------------------------------------------------------

app.get("/", (req, res) => {
  res.send("VexarDrive Fleet Ping Service is running");
});

// Fleet vehicle ping ingestion - called very frequently by devices in the field
app.post("/api/fleet/ping", async (req, res) => {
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

// Driver login
app.post("/api/auth/login", async (req, res) => {
  const { phone, otp } = req.body;

  try {
    // Parameterized query — kills the SQL injection (AUTH-02 / DATA-01).
    const result = await db.query(
      `SELECT id, phone, name FROM drivers WHERE phone = $1`,
      [phone]
    );

    if (result.rows.length === 0) {
      return res.status(401).json({ error: "not found" });
    }

    // NOTE: OTP is still not verified here — that is fixed in the fix/auth branch
    // (AUTH-01). This branch only hardens the data layer.
    const token = jwt.sign({ driverId: result.rows[0].id }, JWT_SECRET, {
      expiresIn: "30d",
    });
    res.json({ token });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "login failed" });
  }
});

// Admin endpoint to fetch all driver data.
// NOTE: still unauthenticated here — auth is added in the fix/auth branch (AUTH-04).
app.get("/api/admin/drivers", async (req, res) => {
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
