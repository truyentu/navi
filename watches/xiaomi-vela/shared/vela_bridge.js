'use strict';
// Xiaomi Vela hardware bridge wrapping @system.interconnect, @system.vibrator,
// @system.brightness, and @system.file (band-safe APIs only; no Watch-S5 BLE/haptic APIs).
// Zero I/O on creation; start() is invoked lazily after Safe-Boot (< 50 ms).

var decoder = require('./uwp_decoder.js');
var tripStateMod = require('./trip_state.js');

var WATCH_APP_VERSION = (1 << 16) | (0 << 8) | 0; // v1.0.0
var DIM_BRIGHTNESS = 40;
var NORMAL_BRIGHTNESS = 180;

var TARGET_CAPABILITIES = {
  CAPSULE: {
    vendorId: 1, formFactor: 2, screenW: 192, screenH: 490, cornerRadiusPx: 0,
    maxAppRamKb: 256, maxMsgBytes: 940, capFlags: 0xFA, colorDepthBits: 16,
    maxVectorPts: 0, watchAppVer: WATCH_APP_VERSION
  },
  BANDPRO: {
    vendorId: 1, formFactor: 1, screenW: 336, screenH: 480, cornerRadiusPx: 48,
    maxAppRamKb: 16384, maxMsgBytes: 940, capFlags: 0xFA, colorDepthBits: 16,
    maxVectorPts: 0, watchAppVer: WATCH_APP_VERSION
  }
};

function bytesToHex(bytes) {
  var hex = '';
  for (var i = 0; i < bytes.length; i += 1) {
    var b = bytes[i] & 0xFF;
    hex += (b < 16 ? '0' : '') + b.toString(16);
  }
  return hex;
}

function normalizeIncomingPayload(rawMsg) {
  if (rawMsg && typeof rawMsg === 'object' && typeof rawMsg.data !== 'undefined') {
    return rawMsg.data;
  }
  return rawMsg;
}

function decodePayloadFlexible(payload) {
  if (payload instanceof Uint8Array || Array.isArray(payload) ||
      (typeof ArrayBuffer !== 'undefined' && payload instanceof ArrayBuffer)) {
    return decoder.decodeUwpFrame(payload);
  }
  if (typeof payload === 'string') {
    var trimmed = payload.trim();
    if (/^[0-9a-fA-F]+$/.test(trimmed) && trimmed.length % 2 === 0) {
      return decoder.decodeFromTransport(trimmed, 'hex');
    }
    return decoder.decodeFromTransport(trimmed, 'base64');
  }
  if (payload && typeof payload === 'object') {
    if (typeof payload.hex === 'string') return decoder.decodeFromTransport(payload.hex, 'hex');
    if (typeof payload.b64 === 'string') return decoder.decodeFromTransport(payload.b64, 'base64');
    if (Array.isArray(payload.bytes)) return decoder.decodeUwpFrame(payload.bytes);
  }
  throw new Error('unsupported_interconnect_payload');
}

function createVelaBridge(opts) {
  var cfg = opts || {};
  var target = String(cfg.target || 'CAPSULE').toUpperCase();
  var platform = cfg.platform || {};
  var nowFn = typeof cfg.nowFn === 'function' ? cfg.nowFn : function () { return Date.now(); };
  var onViewUpdate = typeof cfg.onViewUpdate === 'function' ? cfg.onViewUpdate : null;

  var conn = null;
  var started = false;
  var seq = 0;
  var lastKeepOn = null;
  var lastDimmed = null;
  var stats = { rxFrames: 0, txFrames: 0, txFailed: 0, droppedFrames: 0 };

  function nextSeq() { seq = (seq + 1) & 0xFF; return seq; }

  function sendRawFrame(bytes) {
    if (!conn || typeof conn.send !== 'function') return false;
    var payloadHex = bytesToHex(bytes);
    try {
      conn.send({
        data: payloadHex,
        success: function () { stats.txFrames += 1; },
        fail: function () { stats.txFailed += 1; }
      });
      return true;
    } catch (_err) {
      stats.txFailed += 1;
      return false;
    }
  }

  function applyScreenPolicy(policy) {
    if (!platform.brightness) return;
    var keepOn = Boolean(policy && policy.keepScreenOn);
    var dimmed = Boolean(policy && policy.dimmed);
    if (typeof platform.brightness.setKeepScreenOn === 'function' && lastKeepOn !== keepOn) {
      lastKeepOn = keepOn;
      try { platform.brightness.setKeepScreenOn({ keepScreenOn: keepOn }); } catch (_e1) {}
    }
    if (typeof platform.brightness.setValue === 'function' && lastDimmed !== dimmed) {
      lastDimmed = dimmed;
      try {
        platform.brightness.setValue({ value: dimmed ? DIM_BRIGHTNESS : NORMAL_BRIGHTNESS });
      } catch (_e2) {}
    }
  }

  var state = cfg.tripState || tripStateMod.createTripState({
    target: target,
    fileAdapter: platform.file || null,
    vibrator: platform.vibrator || null,
    timers: cfg.timers || null,
    nextSeq: nextSeq,
    onWatchEvent: sendRawFrame,
    onScreenPolicyChange: applyScreenPolicy,
    onAsyncUpdate: function (vm) { if (onViewUpdate) onViewUpdate(vm); }
  });

  function sendDeviceCapabilities() {
    var base = TARGET_CAPABILITIES[target] || TARGET_CAPABILITIES.CAPSULE;
    var frame = decoder.encodeDeviceCapabilities({
      seq: nextSeq(), flags: 0,
      vendorId: base.vendorId, formFactor: base.formFactor,
      screenW: base.screenW, screenH: base.screenH,
      cornerRadiusPx: base.cornerRadiusPx, maxAppRamKb: base.maxAppRamKb,
      maxMsgBytes: base.maxMsgBytes, capFlags: base.capFlags,
      colorDepthBits: base.colorDepthBits, maxVectorPts: base.maxVectorPts,
      watchAppVer: base.watchAppVer
    });
    return sendRawFrame(frame);
  }

  function handleMessage(rawMsg, overrideNowMs) {
    var ts = typeof overrideNowMs === 'number' ? overrideNowMs : nowFn();
    try {
      var payload = normalizeIncomingPayload(rawMsg);
      var decoded = decodePayloadFlexible(payload);
      stats.rxFrames += 1;
      state.handleDecodedFrame(decoded, ts);
      if (onViewUpdate) onViewUpdate(state.getViewModel());
      return { ok: true, msgType: decoded.msgType };
    } catch (err) {
      stats.droppedFrames += 1;
      return { ok: false, error: err && err.message ? err.message : 'decode_error' };
    }
  }

  function start() {
    if (started) return;
    started = true;
    applyScreenPolicy(state.getViewModel().screenPolicy);
    if (platform.interconnect && typeof platform.interconnect.instance === 'function') {
      conn = platform.interconnect.instance();
      conn.onmessage = function (msg, overrideNowMs) { handleMessage(msg, overrideNowMs); };
      conn.onopen = function () { sendDeviceCapabilities(); };
      if (typeof conn.getReadyState === 'function') {
        conn.getReadyState({
          success: function (res) { if (res && res.status === 1) sendDeviceCapabilities(); },
          fail: function () {}
        });
      } else {
        sendDeviceCapabilities();
      }
    }
  }

  function tick(nowMs) {
    var res = state.tick(typeof nowMs === 'number' ? nowMs : nowFn());
    if (onViewUpdate) onViewUpdate(state.getViewModel());
    return res;
  }

  function stop() {
    started = false;
    applyScreenPolicy({ keepScreenOn: false, dimmed: false });
    if (conn) { conn.onmessage = null; conn.onopen = null; }
    state.destroy();
  }

  return {
    start: start, stop: stop, tick: tick, handleMessage: handleMessage,
    sendDeviceCapabilities: sendDeviceCapabilities, state: state,
    getViewModel: function () { return state.getViewModel(); },
    getStats: function () { return Object.assign({}, stats); }
  };
}

module.exports = {
  TARGET_CAPABILITIES: TARGET_CAPABILITIES,
  bytesToHex: bytesToHex,
  createVelaBridge: createVelaBridge
};
