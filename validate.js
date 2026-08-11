// Lightweight input validation (API-01). Hand-rolled to avoid a dependency for a
// single small payload; returns a list of human-readable errors ([] = valid).

function validatePing(body) {
  const errors = [];
  const b = body || {};

  if (typeof b.vehicleId !== "string" || b.vehicleId.trim() === "") {
    errors.push("vehicleId must be a non-empty string");
  } else if (b.vehicleId.length > 50) {
    errors.push("vehicleId must be at most 50 characters");
  }

  if (typeof b.lat !== "number" || Number.isNaN(b.lat) || b.lat < -90 || b.lat > 90) {
    errors.push("lat must be a number between -90 and 90");
  }
  if (typeof b.lng !== "number" || Number.isNaN(b.lng) || b.lng < -180 || b.lng > 180) {
    errors.push("lng must be a number between -180 and 180");
  }

  // speed is optional, but if present must be a non-negative number.
  if (b.speed !== undefined && (typeof b.speed !== "number" || Number.isNaN(b.speed) || b.speed < 0)) {
    errors.push("speed, if provided, must be a non-negative number");
  }

  // timestamp is optional, but if present must be a parseable date.
  if (b.timestamp !== undefined && Number.isNaN(Date.parse(b.timestamp))) {
    errors.push("timestamp, if provided, must be a valid date/time");
  }

  return errors;
}

module.exports = { validatePing };
