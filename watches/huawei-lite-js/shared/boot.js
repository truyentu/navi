'use strict';
// Non-Blocking Safe-Boot controller (< 50 ms onInit) for Huawei Lite Wearable (M13).
// Defers P2pClient registration via setTimeout(..., 200) inside try/catch + typeof guards
// and auto-exits the Splash state after boot_timeout = 3000 ms so the watch never hangs.

var BOOT_REGISTER_DELAY_MS = 200;
var BOOT_TIMEOUT_MS = 3000;

function defaultTimers() {
  return {
    setTimeout: setTimeout,
    clearTimeout: clearTimeout
  };
}

function createSafeBootController(opts) {
  var cfg = opts || {};
  var timers = cfg.timers || defaultTimers();
  var registerDelayMs = typeof cfg.registerDelayMs === 'number' && cfg.registerDelayMs >= 0
    ? cfg.registerDelayMs : BOOT_REGISTER_DELAY_MS;
  var bootTimeoutMs = typeof cfg.bootTimeoutMs === 'number' && cfg.bootTimeoutMs > 0
    ? cfg.bootTimeoutMs : BOOT_TIMEOUT_MS;
  var onRegisterP2p = typeof cfg.onRegisterP2p === 'function' ? cfg.onRegisterP2p : null;
  var onSplashStateChange = typeof cfg.onSplashStateChange === 'function' ? cfg.onSplashStateChange : null;
  var onBootError = typeof cfg.onBootError === 'function' ? cfg.onBootError : null;

  var scheduled = false;
  var bootCompleted = false;
  var splashVisible = true;
  var destroyed = false;
  var registerTimerId = null;
  var timeoutTimerId = null;

  function clearRegisterTimer() {
    if (registerTimerId !== null) {
      timers.clearTimeout(registerTimerId);
      registerTimerId = null;
    }
  }

  function clearTimeoutTimer() {
    if (timeoutTimerId !== null) {
      timers.clearTimeout(timeoutTimerId);
      timeoutTimerId = null;
    }
  }

  function setSplashVisible(visible, reason) {
    if (splashVisible === visible) return;
    splashVisible = visible;
    if (onSplashStateChange) {
      try {
        onSplashStateChange(visible, reason || 'state');
      } catch (_e) {}
    }
  }

  function markReady(reason) {
    if (destroyed) return;
    clearTimeoutTimer();
    setSplashVisible(false, reason || 'ready');
  }

  function schedule() {
    if (destroyed || scheduled) return;
    scheduled = true;

    registerTimerId = timers.setTimeout(function () {
      registerTimerId = null;
      if (destroyed) return;
      bootCompleted = true;
      if (!onRegisterP2p) {
        markReady('no_p2p');
        return;
      }
      try {
        onRegisterP2p();
      } catch (err) {
        var msg = err && err.message ? String(err.message) : 'boot_register_error';
        if (onBootError) {
          try { onBootError(msg); } catch (_e2) {}
        }
        markReady('register_error');
      }
    }, registerDelayMs);

    timeoutTimerId = timers.setTimeout(function () {
      timeoutTimerId = null;
      if (destroyed) return;
      setSplashVisible(false, 'boot_timeout');
    }, bootTimeoutMs);
  }

  function destroy() {
    destroyed = true;
    clearRegisterTimer();
    clearTimeoutTimer();
  }

  return {
    schedule: schedule,
    markReady: markReady,
    destroy: destroy,
    isSplashVisible: function () { return splashVisible; },
    isBootCompleted: function () { return bootCompleted; },
    isDestroyed: function () { return destroyed; }
  };
}

module.exports = {
  BOOT_REGISTER_DELAY_MS: BOOT_REGISTER_DELAY_MS,
  BOOT_TIMEOUT_MS: BOOT_TIMEOUT_MS,
  createSafeBootController: createSafeBootController
};
