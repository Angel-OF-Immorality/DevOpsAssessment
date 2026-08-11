// OTP delivery — PLACEHOLDER (see ADR-0003).
//
// This is a deliberate stub, not a real SMS integration. To go to production,
// replace the body of sendOtp() with a real provider (e.g. Twilio, Azure
// Communication Services, AWS SNS) — the interface (phone, code) stays the same,
// so nothing else in the app needs to change.
//
// Security note: the actual code is only ever logged outside production. In
// production we log that a message was dispatched, never the code itself.

const config = require("./config");

async function sendOtp(phone, code) {
  if (config.env === "production") {
    // TODO: call the real SMS provider here.
    console.log(`[sms:placeholder] OTP dispatched to ${phone}`);
    return { delivered: true, provider: "placeholder" };
  }
  // Non-production: surface the code to the log for local/testing convenience.
  console.log(`[sms:placeholder] OTP for ${phone}: ${code}`);
  return { delivered: true, provider: "placeholder", code };
}

module.exports = { sendOtp };
