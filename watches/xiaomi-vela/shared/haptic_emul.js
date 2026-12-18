'use strict';
// Safe setTimeout-emulated haptic driver for Band 9 (CAPSULE) & Band 9 Pro (BANDPRO).
// Uses @system.vibrator vibrate({ mode: 'short' | 'long' }) ONLY (band-safe API).
// Cooldown >= 15s for nav alerts; exempts P0 safety codes: 8 (Arrived), 9 (LinkLost), 10 (CallLoop).

var DEFAULT_COOLDOWN_MS = 15000;
var CALL_LOOP_INTERVAL_MS = 1400;
var MAX_CALL_LOOP_MS = 60000;

var PATTERNS = {
  1: [{ d: 0, m: 'short' }], // PreTurn200m
  2: [{ d: 0, m: 'short' }, { d: 180, m: 'short' }], // TurnLeft
  3: [{ d: 0, m: 'long' }], // TurnRight
  4: [{ d: 0, m: 'long' }, { d: 280, m: 'short' }, { d: 460, m: 'short' }], // UTurn
  5: [{ d: 0, m: 'short' }, { d: 160, m: 'long' }], // SpeedCamAlert
  6: [{ d: 0, m: 'long' }, { d: 300, m: 'long' }], // OverSpeed
  7: [{ d: 0, m: 'short' }, { d: 160, m: 'short' }, { d: 320, m: 'long' }], // OffRoute
  8: [{ d: 0, m: 'long' }, { d: 280, m: 'short' }], // Arrived (P0 exempt)
  9: [{ d: 0, m: 'long' }, { d: 350, m: 'short' }, { d: 550, m: 'long' }], // LinkLost (P0 exempt)
  10: [{ d: 0, m: 'long' }, { d: 320, m: 'short' }] // IncomingCallLoop (P0 exempt)
};

function defaultTimers() {
  return {
    setTimeout: function (fn, ms) { return setTimeout(fn, ms); },
    clearTimeout: function (id) { clearTimeout(id); }
  };
}

function createHapticEmulator(opts) {
  var cfg = opts || {};
  var vibrator = cfg.vibrator || null;
  var timers = cfg.timers || defaultTimers();
  var cooldownMs = typeof cfg.cooldownMs === 'number' ? Math.max(15000, cfg.cooldownMs) : DEFAULT_COOLDOWN_MS;
  var maxCallLoopMs = typeof cfg.maxCallLoopMs === 'number' ? cfg.maxCallLoopMs : MAX_CALL_LOOP_MS;

  var lastNavHapticAtMs = -100000;
  var activeTimerIds = [];
  var callLoopTimerId = null;
  var callLoopActive = false;
  var callLoopElapsedMs = 0;

  function firePulse(mode) {
    if (!vibrator || typeof vibrator.vibrate !== 'function') return;
    try {
      vibrator.vibrate({ mode: mode === 'long' ? 'long' : 'short' });
    } catch (_err) {
      // Ignore hardware vibration transient errors.
    }
  }

  function removeTimerId(id) {
    var idx = activeTimerIds.indexOf(id);
    if (idx >= 0) activeTimerIds.splice(idx, 1);
  }

  function clearPulseTimers() {
    for (var i = 0; i < activeTimerIds.length; i += 1) {
      timers.clearTimeout(activeTimerIds[i]);
    }
    activeTimerIds = [];
  }

  function scheduleSequence(steps) {
    for (var i = 0; i < steps.length; i += 1) {
      (function (step) {
        if (step.d === 0) {
          firePulse(step.m);
        } else {
          var tid = null;
          tid = timers.setTimeout(function () {
            removeTimerId(tid);
            firePulse(step.m);
          }, step.d);
          activeTimerIds.push(tid);
        }
      })(steps[i]);
    }
  }

  function scheduleNextCallLoop() {
    if (!callLoopActive) return;
    if (callLoopElapsedMs >= maxCallLoopMs) {
      stopCallLoop();
      return;
    }
    scheduleSequence(PATTERNS[10]);
    callLoopTimerId = timers.setTimeout(function () {
      callLoopTimerId = null;
      callLoopElapsedMs += CALL_LOOP_INTERVAL_MS;
      if (callLoopActive) scheduleNextCallLoop();
    }, CALL_LOOP_INTERVAL_MS);
  }

  function stopCallLoop() {
    callLoopActive = false;
    callLoopElapsedMs = 0;
    if (callLoopTimerId !== null) {
      timers.clearTimeout(callLoopTimerId);
      callLoopTimerId = null;
    }
    clearPulseTimers();
  }

  function trigger(hapticCode, nowMs) {
    var code = Number(hapticCode) || 0;
    if (code <= 0 || !PATTERNS[code]) return false;

    if (code === 10) {
      if (!callLoopActive) {
        callLoopActive = true;
        callLoopElapsedMs = 0;
        scheduleNextCallLoop();
      }
      return true;
    }

    var ts = typeof nowMs === 'number' ? nowMs : Date.now();
    if (ts < lastNavHapticAtMs) {
      lastNavHapticAtMs = ts - cooldownMs;
    }
    var isExempt = code === 8 || code === 9; // Arrived & Watchdog LinkLost bypass nav cooldown
    if (!isExempt && ts - lastNavHapticAtMs < cooldownMs) {
      return false;
    }
    if (!isExempt) {
      lastNavHapticAtMs = ts;
    }
    clearPulseTimers();
    scheduleSequence(PATTERNS[code]);
    return true;
  }

  function cancelAll() {
    stopCallLoop();
  }

  return {
    trigger: trigger,
    stopCallLoop: stopCallLoop,
    cancelAll: cancelAll,
    isCallLoopActive: function () { return callLoopActive; },
    getActiveTimerCount: function () { return activeTimerIds.length + (callLoopTimerId !== null ? 1 : 0); }
  };
}

module.exports = {
  DEFAULT_COOLDOWN_MS: DEFAULT_COOLDOWN_MS,
  MAX_CALL_LOOP_MS: MAX_CALL_LOOP_MS,
  PATTERNS: PATTERNS,
  createHapticEmulator: createHapticEmulator
};
