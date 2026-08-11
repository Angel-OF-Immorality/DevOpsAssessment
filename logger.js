// Minimal structured logger (JSON lines). Emits one JSON object per line to
// stdout/stderr so the platform (Container Apps → Log Analytics / App Insights)
// can index fields directly — no log-parsing rules needed. Level is controlled
// by LOG_LEVEL (default "info").
//
// Never log secrets or full request bodies. Callers pass explicit fields.

const LEVELS = { debug: 10, info: 20, warn: 30, error: 40 };
const threshold = LEVELS[process.env.LOG_LEVEL] || LEVELS.info;

function emit(level, msg, fields = {}) {
  if (LEVELS[level] < threshold) return;
  const record = {
    ts: new Date().toISOString(),
    level,
    msg,
    service: "fleet-ping",
    env: process.env.NODE_ENV || "development",
    ...fields,
  };
  const stream = LEVELS[level] >= LEVELS.warn ? process.stderr : process.stdout;
  stream.write(`${JSON.stringify(record)}\n`);
}

module.exports = {
  debug: (msg, fields) => emit("debug", msg, fields),
  info: (msg, fields) => emit("info", msg, fields),
  warn: (msg, fields) => emit("warn", msg, fields),
  error: (msg, fields) => emit("error", msg, fields),
};
