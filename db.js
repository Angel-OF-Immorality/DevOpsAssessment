// Shared PostgreSQL connection pool.
//
// Previously every request opened and tore down its own `pg.Client` (DATA-02) —
// a connection storm on the high-frequency ping path. A single pooled instance is
// created once at startup and reused; `pool.query()` acquires and releases a
// connection automatically, so callers never leak connections on the error path
// (DATA-05).

const { Pool } = require("pg");
const config = require("./config");
const logger = require("./logger");

const pool = new Pool({
  host: config.db.host,
  port: config.db.port,
  user: config.db.user,
  password: config.db.password,
  database: config.db.database,
  max: 10, // cap concurrent connections
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 5000, // fail fast instead of hanging (relates to NODE-05)
});

// A pool-level error handler prevents an idle-client error from becoming an
// unhandled 'error' event that crashes the process.
pool.on("error", (err) => {
  logger.error("unexpected idle client error in pg pool", { err: err.message });
});

module.exports = {
  query: (text, params) => pool.query(text, params),
  pool,
};
