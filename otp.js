// Server-side OTP generation and verification (AUTH-01).
//
// Only the HMAC-SHA256 hash of a code is ever stored. Codes are 6 digits,
// single-use, time-limited, and attempt-capped. Delivery is stubbed (see
// ADR-0003) — wire a real SMS provider before production.

const crypto = require("crypto");
const config = require("./config");
const db = require("./db");

function generateCode() {
  // 6-digit, zero-padded, cryptographically random.
  return crypto.randomInt(0, 1_000_000).toString().padStart(6, "0");
}

function hashCode(code) {
  return crypto.createHmac("sha256", config.otp.pepper).update(code).digest("hex");
}

function safeEqualHex(a, b) {
  const ba = Buffer.from(a, "hex");
  const bb = Buffer.from(b, "hex");
  if (ba.length !== bb.length) return false;
  return crypto.timingSafeEqual(ba, bb);
}

// Issue a code for a phone that belongs to a known driver. Invalidates prior
// unconsumed codes for that phone, then stores the new hash.
async function issueCode(phone) {
  const code = generateCode();
  const codeHash = hashCode(code);
  await db.query(
    `UPDATE otp_codes SET consumed_at = NOW()
       WHERE phone = $1 AND consumed_at IS NULL`,
    [phone]
  );
  await db.query(
    `INSERT INTO otp_codes (phone, code_hash, expires_at)
       VALUES ($1, $2, NOW() + ($3 || ' seconds')::interval)`,
    [phone, codeHash, String(config.otp.ttlSeconds)]
  );
  return code; // caller decides how/whether to expose it (stubbed delivery)
}

// Verify a submitted code. Returns true on success (and consumes the code).
// Enforces expiry and a max-attempts cap.
async function verifyCode(phone, submitted) {
  if (typeof submitted !== "string" || !/^\d{6}$/.test(submitted)) return false;

  const { rows } = await db.query(
    `SELECT id, code_hash, attempts, expires_at
       FROM otp_codes
      WHERE phone = $1 AND consumed_at IS NULL AND expires_at > NOW()
      ORDER BY id DESC
      LIMIT 1`,
    [phone]
  );
  if (rows.length === 0) return false;

  const row = rows[0];
  if (row.attempts >= config.otp.maxAttempts) {
    // Burn it — too many tries.
    await db.query(`UPDATE otp_codes SET consumed_at = NOW() WHERE id = $1`, [row.id]);
    return false;
  }

  const ok = safeEqualHex(hashCode(submitted), row.code_hash);
  if (!ok) {
    await db.query(`UPDATE otp_codes SET attempts = attempts + 1 WHERE id = $1`, [row.id]);
    return false;
  }

  await db.query(`UPDATE otp_codes SET consumed_at = NOW() WHERE id = $1`, [row.id]);
  return true;
}

module.exports = { issueCode, verifyCode };
