// JWT signing + authorization middleware (AUTH-03, AUTH-04, AUTH-05).

const jwt = require("jsonwebtoken");
const config = require("./config");

function signToken(driver) {
  return jwt.sign(
    { driverId: driver.id, isAdmin: !!driver.is_admin },
    config.jwtSecret,
    { expiresIn: config.jwtExpiresIn }
  );
}

// Requires a valid Bearer token; attaches the decoded claims to req.driver.
function requireAuth(req, res, next) {
  const header = req.headers.authorization || "";
  const [scheme, token] = header.split(" ");
  if (scheme !== "Bearer" || !token) {
    return res.status(401).json({ error: "missing or malformed Authorization header" });
  }
  try {
    req.driver = jwt.verify(token, config.jwtSecret);
    return next();
  } catch (err) {
    return res.status(401).json({ error: "invalid or expired token" });
  }
}

// Requires the authenticated caller to be an admin. Use after requireAuth.
function requireAdmin(req, res, next) {
  if (!req.driver || !req.driver.isAdmin) {
    return res.status(403).json({ error: "admin privilege required" });
  }
  return next();
}

module.exports = { signToken, requireAuth, requireAdmin };
