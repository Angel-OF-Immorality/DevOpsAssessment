CREATE TABLE IF NOT EXISTS drivers (
  id SERIAL PRIMARY KEY,
  phone VARCHAR(15) UNIQUE NOT NULL,
  name VARCHAR(100),
  created_at TIMESTAMP DEFAULT NOW()
);

-- Minimal role flag so the admin PII endpoint can require an admin (AUTH-04).
ALTER TABLE drivers ADD COLUMN IF NOT EXISTS is_admin BOOLEAN NOT NULL DEFAULT false;

-- Server-side OTP store (AUTH-01). Only the HMAC hash of the code is stored,
-- never the code itself; codes are single-use, time-limited, attempt-capped.
CREATE TABLE IF NOT EXISTS otp_codes (
  id SERIAL PRIMARY KEY,
  phone VARCHAR(15) NOT NULL,
  code_hash TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  attempts INT NOT NULL DEFAULT 0,
  consumed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_otp_codes_phone ON otp_codes (phone);

CREATE TABLE IF NOT EXISTS fleet_pings (
  id SERIAL PRIMARY KEY,
  vehicle_id VARCHAR(50) NOT NULL,
  lat DECIMAL(9,6),
  lng DECIMAL(9,6),
  speed DECIMAL(5,2),
  ts TIMESTAMP,
  created_at TIMESTAMP DEFAULT NOW()
);

-- Support per-vehicle, most-recent-first reads on a high-volume table (DATA-03).
CREATE INDEX IF NOT EXISTS idx_fleet_pings_vehicle_ts ON fleet_pings (vehicle_id, ts DESC);
