'use strict';
// Huawei Lite Wearable API 6 hardware adapters (ES5.1, lazy-resolved after Safe-Boot).
// Wraps @system.vibrator, @system.brightness, and Lite Wearable P2pClient message builder.

var BRIGHTNESS_NORMAL = 180;
var BRIGHTNESS_DIM = 40;
var BRIGHTNESS_OLED_SLEEP = 5;

function safeRequireModule(modName) {
  try {
    return require(modName);
  } catch (_e) {
    return null;
  }
}

function resolvePlatform(overrides) {
  var base = overrides || {};
  return {
    p2pClient: base.p2pClient || null,
    Message: base.Message || null,
    Builder: base.Builder || null,
    vibrator: base.vibrator || safeRequireModule('@system.vibrator'),
    brightness: base.brightness || safeRequireModule('@system.brightness')
  };
}

function extractIncomingBase64(rawMsg) {
  if (typeof rawMsg === 'string') return rawMsg;
  if (rawMsg && typeof rawMsg === 'object') {
    if (typeof rawMsg.data === 'string') return rawMsg.data;
    if (typeof rawMsg.message === 'string') return rawMsg.message;
  }
  return null;
}

function buildWearEngineMessage(platform, b64Text) {
  if (platform && typeof platform.Message === 'function' && typeof platform.Builder === 'function') {
    try {
      var builder = new platform.Builder();
      if (typeof builder.setDescription === 'function') builder.setDescription(b64Text);
      var msg = new platform.Message();
      if (typeof msg.builder !== 'undefined') msg.builder = builder;
      msg.data = b64Text;
      return msg;
    } catch (_e) {}
  }
  return { data: b64Text };
}

function vibrateSafe(platform, mode) {
  if (!platform || !platform.vibrator || typeof platform.vibrator.vibrate !== 'function') return;
  try {
    platform.vibrator.vibrate({ mode: mode === 'long' ? 'long' : 'short' });
  } catch (_e) {}
}

function createBrightnessDriver() {
  var lastKeepOn = null;
  var lastBrightness = null;
  var tempWakeUntilMs = 0;

  function apply(platform, policy, phase, nowMs) {
    if (!platform || !platform.brightness) return;
    var activeNav = phase === 'NAVIGATING';
    var awakeByTap = activeNav && typeof nowMs === 'number' && nowMs < tempWakeUntilMs;
    var keepOn = Boolean((policy && policy.keepScreenOn) || awakeByTap);
    var targetVal = BRIGHTNESS_NORMAL;
    if (activeNav && !keepOn) {
      if (policy && policy.dimmed) targetVal = BRIGHTNESS_DIM;
      else if (policy && policy.powerMode === 'TRUE_BLACK_OLED') targetVal = BRIGHTNESS_OLED_SLEEP;
    }
    if (typeof platform.brightness.setKeepScreenOn === 'function' && lastKeepOn !== keepOn) {
      lastKeepOn = keepOn;
      try { platform.brightness.setKeepScreenOn({ keepScreenOn: keepOn }); } catch (_e1) {}
    }
    if (typeof platform.brightness.setValue === 'function' && lastBrightness !== targetVal) {
      lastBrightness = targetVal;
      try { platform.brightness.setValue({ value: targetVal }); } catch (_e2) {}
    }
  }

  return {
    apply: apply,
    wakeUntil: function (untilMs) { tempWakeUntilMs = untilMs; },
    reset: function () { tempWakeUntilMs = 0; }
  };
}

module.exports = {
  BRIGHTNESS_NORMAL: BRIGHTNESS_NORMAL,
  BRIGHTNESS_DIM: BRIGHTNESS_DIM,
  BRIGHTNESS_OLED_SLEEP: BRIGHTNESS_OLED_SLEEP,
  resolvePlatform: resolvePlatform,
  extractIncomingBase64: extractIncomingBase64,
  buildWearEngineMessage: buildWearEngineMessage,
  vibrateSafe: vibrateSafe,
  createBrightnessDriver: createBrightnessDriver
};
