'use strict';
// Huawei Lite Wearable API 6 hardware adapters (ES5.1, lazy-resolved after Safe-Boot).
// Wraps wearengine.js P2pClient/Message/Builder, @system.vibrator, and @system.brightness.

var BRIGHTNESS_NORMAL = 180;
var BRIGHTNESS_DIM = 40;
var BRIGHTNESS_OLED_SLEEP = 5;

function loadSystemVibrator() {
  try {
    return require('@system.vibrator');
  } catch (_e) {
    return null;
  }
}

function loadSystemBrightness() {
  try {
    return require('@system.brightness');
  } catch (_e) {
    return null;
  }
}

function unwrapWearEngine(raw) {
  if (!raw || typeof raw !== 'object') return null;
  if (typeof raw.P2pClient !== 'function' && raw.default && typeof raw.default === 'object') {
    return raw.default;
  }
  return raw;
}

function resolveWearEngineSdk(base) {
  var globalSdk = typeof wearEngine !== 'undefined' ? wearEngine : null;
  var sdk = unwrapWearEngine(base.wearEngine) || unwrapWearEngine(globalSdk) || null;

  var P2pCtor = (sdk && typeof sdk.P2pClient === 'function')
    ? sdk.P2pClient
    : (typeof P2pClient === 'function' ? P2pClient : null);
  var MsgCtor = base.Message ||
    (sdk && typeof sdk.Message === 'function' ? sdk.Message : null) ||
    (typeof Message === 'function' ? Message : null);
  var BldCtor = base.Builder ||
    (sdk && typeof sdk.Builder === 'function' ? sdk.Builder : null) ||
    (typeof Builder === 'function' ? Builder : null);

  var client = base.p2pClient !== undefined ? base.p2pClient : null;
  if (base.p2pClient === undefined && P2pCtor) {
    try {
      client = new P2pCtor();
    } catch (_eCtor) {
      client = null;
    }
  }
  return { p2pClient: client, Message: MsgCtor, Builder: BldCtor };
}

function resolvePlatform(overrides) {
  var base = overrides || {};
  var we = resolveWearEngineSdk(base);
  var vib = base.vibrator !== undefined ? base.vibrator : loadSystemVibrator();
  var bri = base.brightness !== undefined ? base.brightness : loadSystemBrightness();
  if (vib && typeof vib.vibrate !== 'function' && vib.default) vib = vib.default;
  if (bri && typeof bri.setValue !== 'function' && typeof bri.setKeepScreenOn !== 'function' && bri.default) {
    bri = bri.default;
  }
  return {
    p2pClient: we.p2pClient,
    Message: we.Message,
    Builder: we.Builder,
    vibrator: vib || null,
    brightness: bri || null
  };
}

function extractIncomingBase64(rawMsg) {
  if (typeof rawMsg === 'string') return rawMsg;
  if (!rawMsg || typeof rawMsg !== 'object') return null;
  if (rawMsg.isFileType === true) return null;
  if (typeof rawMsg.getData === 'function') {
    try {
      var gd = rawMsg.getData();
      if (typeof gd === 'string') return gd;
    } catch (_e1) {}
  }
  if (typeof rawMsg.getDescription === 'function') {
    try {
      var gdesc = rawMsg.getDescription();
      if (typeof gdesc === 'string') return gdesc;
    } catch (_e2) {}
  }
  if (typeof rawMsg.data === 'string') return rawMsg.data;
  if (typeof rawMsg.description === 'string') return rawMsg.description;
  if (typeof rawMsg.message === 'string') return rawMsg.message;
  if (rawMsg.builder && typeof rawMsg.builder.description === 'string') {
    return rawMsg.builder.description;
  }
  return null;
}

function buildWearEngineMessage(platform, b64Text) {
  if (platform && typeof platform.Message === 'function' && typeof platform.Builder === 'function') {
    try {
      var builder = new platform.Builder();
      if (typeof builder.setDescription === 'function') builder.setDescription(b64Text);
      else builder.description = b64Text;
      var msg = new platform.Message();
      if (typeof msg.setBuilder === 'function') msg.setBuilder(builder);
      else msg.builder = builder;
      try {
        if (typeof msg.data === 'undefined') msg.data = b64Text;
      } catch (_eData) {}
      return msg;
    } catch (_e) {}
  }
  return { data: b64Text };
}

function parseNumericToken(val) {
  if (typeof val === 'number' && isFinite(val)) return val;
  if (typeof val === 'string' && /^\d+$/.test(val)) return Number(val);
  return null;
}

function parseSendResultCode(res) {
  var direct = parseNumericToken(res);
  if (direct !== null) return direct;
  if (res && typeof res === 'object') {
    var byCode = parseNumericToken(res.code);
    if (byCode !== null) return byCode;
    var byData = parseNumericToken(res.data);
    if (byData !== null) return byData;
  }
  return -1; // Fail-closed on unknown/malformed send result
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
      var keepFailed = false;
      try {
        platform.brightness.setKeepScreenOn({
          keepScreenOn: keepOn,
          fail: function () { keepFailed = true; if (lastKeepOn === keepOn) lastKeepOn = null; }
        });
        if (!keepFailed) lastKeepOn = keepOn;
      } catch (_e1) {}
    }
    if (typeof platform.brightness.setValue === 'function' && lastBrightness !== targetVal) {
      var valFailed = false;
      try {
        platform.brightness.setValue({
          value: targetVal,
          fail: function () { valFailed = true; if (lastBrightness === targetVal) lastBrightness = null; }
        });
        if (!valFailed) lastBrightness = targetVal;
      } catch (_e2) {}
    }
  }

  return {
    apply: apply,
    wakeUntil: function (untilMs) { tempWakeUntilMs = untilMs; },
    reset: function () { tempWakeUntilMs = 0; lastKeepOn = null; lastBrightness = null; }
  };
}

module.exports = {
  BRIGHTNESS_NORMAL: BRIGHTNESS_NORMAL,
  BRIGHTNESS_DIM: BRIGHTNESS_DIM,
  BRIGHTNESS_OLED_SLEEP: BRIGHTNESS_OLED_SLEEP,
  resolvePlatform: resolvePlatform,
  extractIncomingBase64: extractIncomingBase64,
  buildWearEngineMessage: buildWearEngineMessage,
  parseSendResultCode: parseSendResultCode,
  vibrateSafe: vibrateSafe,
  createBrightnessDriver: createBrightnessDriver
};
