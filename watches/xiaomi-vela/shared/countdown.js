'use strict';
// MCU smooth distance countdown (4-5 Hz) and 5s/10s link Watchdog for Xiaomi Vela.

var DEFAULT_TICK_MS = 200; // 5 Hz (within 4-5 Hz spec)
var MAX_EXTRAPOLATION_MS = 1500;
var DEFAULT_STALE_MS = 5000;
var DEFAULT_LOST_MS = 10000;

function createCountdown(opts) {
  var cfg = opts || {};
  var tickIntervalMs = typeof cfg.tickIntervalMs === 'number' ? cfg.tickIntervalMs : DEFAULT_TICK_MS;
  var maxExtrapolationMs = typeof cfg.maxExtrapolationMs === 'number' ? cfg.maxExtrapolationMs : MAX_EXTRAPOLATION_MS;

  var anchorDistM = 0;
  var displayDistM = 0;
  var speedMps = 0;
  var anchorAtMs = 0;
  var frozen = true;

  function anchor(maneuverDistM, speedKphX10, nowMs, stateFlags) {
    var dist = Math.max(0, Math.round(maneuverDistM || 0));
    var flags = stateFlags || {};
    anchorDistM = dist;
    displayDistM = dist;
    speedMps = Math.max(0, (speedKphX10 || 0) / 36.0);
    anchorAtMs = nowMs || 0;
    frozen = !flags.navActive || Boolean(flags.arrived) || Boolean(flags.offRoute) ||
      Boolean(flags.inTunnel) || Boolean(flags.gpsWeak) || speedMps <= 0;
    return {
      displayDistM: displayDistM,
      frozen: frozen,
      tickIntervalMs: tickIntervalMs
    };
  }

  function step(nowMs, forceFreeze) {
    if (frozen || forceFreeze || anchorAtMs <= 0) {
      return { displayDistM: displayDistM, frozen: true };
    }
    var elapsedMs = Math.max(0, (nowMs || 0) - anchorAtMs);
    var clampedMs = Math.min(elapsedMs, maxExtrapolationMs);
    var traveledM = (speedMps * clampedMs) / 1000.0;
    displayDistM = Math.max(0, Math.round(anchorDistM - traveledM));
    return { displayDistM: displayDistM, frozen: false };
  }

  function reset() {
    anchorDistM = 0;
    displayDistM = 0;
    speedMps = 0;
    anchorAtMs = 0;
    frozen = true;
  }

  return {
    tickIntervalMs: tickIntervalMs,
    anchor: anchor,
    step: step,
    reset: reset,
    getDisplayDistM: function () { return displayDistM; }
  };
}

function createWatchdog(opts) {
  var cfg = opts || {};
  var staleMs = typeof cfg.staleMs === 'number' ? cfg.staleMs : DEFAULT_STALE_MS;
  var lostMs = typeof cfg.lostMs === 'number' ? cfg.lostMs : DEFAULT_LOST_MS;

  var lastPacketAtMs = 0;
  var linkState = 'IDLE';
  var lostAlertFired = false;

  function markPacket(nowMs) {
    lastPacketAtMs = nowMs || 0;
    linkState = 'OK';
    lostAlertFired = false;
  }

  function evaluate(nowMs, isNavigating) {
    if (!isNavigating || lastPacketAtMs <= 0) {
      linkState = isNavigating ? 'OK' : 'IDLE';
      return { linkState: linkState, silenceMs: 0, triggerHapticCode: 0 };
    }
    var silenceMs = Math.max(0, (nowMs || 0) - lastPacketAtMs);
    var triggerHapticCode = 0;
    if (silenceMs > lostMs) {
      linkState = 'LOST';
      if (!lostAlertFired) {
        lostAlertFired = true;
        triggerHapticCode = 9; // LinkLost
      }
    } else if (silenceMs > staleMs) {
      linkState = 'STALE';
    } else {
      linkState = 'OK';
    }
    return { linkState: linkState, silenceMs: silenceMs, triggerHapticCode: triggerHapticCode };
  }

  function reset() {
    lastPacketAtMs = 0;
    linkState = 'IDLE';
    lostAlertFired = false;
  }

  return {
    markPacket: markPacket,
    evaluate: evaluate,
    reset: reset,
    getLinkState: function () { return linkState; }
  };
}

module.exports = {
  DEFAULT_TICK_MS: DEFAULT_TICK_MS,
  createCountdown: createCountdown,
  createWatchdog: createWatchdog
};
