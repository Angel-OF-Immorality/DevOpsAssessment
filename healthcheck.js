// Container healthcheck, runnable WITHOUT a shell (the runtime image is
// distroless — no /bin/sh). Docker invokes this via the exec-form HEALTHCHECK.
// Exits 0 if the app answers /healthz with 200, non-zero otherwise.

const http = require("http");

const port = process.env.PORT || 3000;
const req = http.get(
  { host: "127.0.0.1", port, path: "/healthz", timeout: 2500 },
  (res) => process.exit(res.statusCode === 200 ? 0 : 1)
);

req.on("error", () => process.exit(1));
req.on("timeout", () => {
  req.destroy();
  process.exit(1);
});
