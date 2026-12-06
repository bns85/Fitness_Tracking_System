"use strict";

/**
 * src/config/redis.js opens an ioredis client as soon as it is required.
 * Nothing in the request path closes it, so a test process would keep the
 * event loop alive forever and `node --test` would never exit.
 *
 * Call this from an `after()` hook once the HTTP server has been closed.
 */
function closeSharedHandles() {
  let redis;
  try {
    redis = require("../../src/config/redis");
  } catch (_) {
    return;
  }
  if (redis && typeof redis.disconnect === "function") {
    try {
      redis.disconnect();
    } catch (_) {
      /* already closed */
    }
  }
}

module.exports = { closeSharedHandles };
