'use strict';
// Huawei Lite Wearable P2P Wear Engine bridge (ES5.1, BASE64_WRAP <= 1024 B, 1-in-flight).
// Strictly forbids sendFile, forbids synchronous P2pClient.ping() in onInit, and preserves
// Zero-Spam Idle Silence (0 TX packets during IDLE).

var fsmMod = require('./generated/fsm.js');
var uwpMod = require('./generated/uwp.js');
var ioMod = require('./platform_io.js');

var DEFAULT_PEER_PKG = 'vn.navi.mobile';
var DEFAULT_PEER_FP = 'NAVI2_COMPANION_FP_V1';
var MAX_BASE64_CHARS = uwpMod.DEFAULT_BASE64_MAX_CHARS;
var FORCE_UNLOCK_MS = 1500;
var MAX_TX_QUEUE = 8;

function defaultTimers() {
  return { setTimeout: setTimeout, clearTimeout: clearTimeout };
}

function createP2pBridge(opts) {
  var cfg = opts || {};
  var archetype = cfg.archetype === 'ROUND' ? 'ROUND' : 'RECT';
  var screenW = typeof cfg.screenW === 'number' ? cfg.screenW : (archetype === 'ROUND' ? 466 : 408);
  var screenH = typeof cfg.screenH === 'number' ? cfg.screenH : (archetype === 'ROUND' ? 466 : 480);
  var cornerRadiusPx = typeof cfg.cornerRadiusPx === 'number' ? cfg.cornerRadiusPx : (archetype === 'ROUND' ? 233 : 68);
  var peerPkgName = typeof cfg.peerPkgName === 'string' && cfg.peerPkgName.length > 0 ? cfg.peerPkgName : DEFAULT_PEER_PKG;
  var peerFingerPrint = typeof cfg.peerFingerPrint === 'string' && cfg.peerFingerPrint.length > 0 ? cfg.peerFingerPrint : DEFAULT_PEER_FP;
  var nowFn = typeof cfg.nowFn === 'function' ? cfg.nowFn : function () { return Date.now(); };
  var timers = cfg.timers || defaultTimers();
  var onViewUpdate = typeof cfg.onViewUpdate === 'function' ? cfg.onViewUpdate : null;
  var onRegistered = typeof cfg.onRegistered === 'function' ? cfg.onRegistered : null;

  var platform = null;
  var bright = ioMod.createBrightnessDriver();
  var started = false;
  var sessionEpoch = 0;
  var receiverRegistered = false;
  var isTransferring = false;
  var unlockTimerId = null;
  var txQueue = [];
  var capSeq = 0;
  var stats = {
    rxFrames: 0, txFrames: 0, txFailed: 0,
    droppedFrames: 0, forceUnlocks: 0, queuedTx: 0
  };

  function clearUnlockTimer() {
    if (unlockTimerId !== null) {
      timers.clearTimeout(unlockTimerId);
      unlockTimerId = null;
    }
  }

  function finishCurrentTx(ok) {
    clearUnlockTimer();
    isTransferring = false;
    if (ok) stats.txFrames += 1;
    else stats.txFailed += 1;
    drainTxQueue();
  }

  function drainTxQueue() {
    if (!started || isTransferring || txQueue.length === 0) return;
    var client = platform ? platform.p2pClient : null;
    if (!client || typeof client.send !== 'function') {
      txQueue = [];
      stats.queuedTx = 0;
      return;
    }
    var b64Payload = txQueue.shift();
    stats.queuedTx = txQueue.length;
    if (typeof b64Payload !== 'string' || b64Payload.length === 0 || b64Payload.length > MAX_BASE64_CHARS) {
      stats.txFailed += 1;
      drainTxQueue();
      return;
    }

    isTransferring = true;
    var myEpoch = sessionEpoch;
    var completed = false;
    function onDone(ok) {
      if (completed || !started || myEpoch !== sessionEpoch) return;
      completed = true;
      finishCurrentTx(ok);
    }

    unlockTimerId = timers.setTimeout(function () {
      if (completed || !started || myEpoch !== sessionEpoch) return;
      unlockTimerId = null;
      completed = true;
      stats.forceUnlocks += 1;
      stats.txFailed += 1;
      isTransferring = false;
      drainTxQueue();
    }, FORCE_UNLOCK_MS);

    try {
      var msg = ioMod.buildWearEngineMessage(platform, b64Payload);
      client.send(msg, {
        // Wear Engine fires onSuccess upon native submit; delivery finishes in onSendResult(207/206) or timeout.
        onSuccess: function () {},
        onSendProgress: function () {},
        onFailure: function () { onDone(false); },
        onSendResult: function (res) {
          if (!started || myEpoch !== sessionEpoch) return;
          var code = ioMod.parseSendResultCode(res);
          onDone(code === 207 || code === 0);
        }
      });
    } catch (_err) {
      onDone(false);
    }
  }

  function enqueueBase64Tx(b64Text) {
    if (!started) return false;
    if (typeof b64Text !== 'string' || b64Text.length === 0 || b64Text.length > MAX_BASE64_CHARS) {
      stats.txFailed += 1;
      return false;
    }
    if (txQueue.length >= MAX_TX_QUEUE) txQueue.shift();
    txQueue.push(b64Text);
    stats.queuedTx = txQueue.length;
    drainTxQueue();
    return true;
  }

  var fsm = cfg.fsm || fsmMod.createWatchFsm({
    archetype: archetype,
    screenW: screenW,
    screenH: screenH,
    cornerRadiusPx: cornerRadiusPx,
    maxVectorPts: 45,
    nowMs: nowFn(),
    timers: timers,
    vibrateFn: function (mode) { ioMod.vibrateSafe(platform, mode); },
    onWatchEventBase64: function (b64) { enqueueBase64Tx(b64); },
    onScreenPolicyChange: function (policy) {
      var vmPhase = fsm ? fsm.getViewModel().phase : 'IDLE';
      bright.apply(platform, policy, vmPhase, nowFn());
    }
  });

  function sendDeviceCapabilities() {
    capSeq = (capSeq + 1) & 0xFF;
    var caps = archetype === 'ROUND'
      ? uwpMod.buildRound466Capabilities(capSeq)
      : uwpMod.buildFit5Capabilities(capSeq, true);
    var b64 = uwpMod.encodeBase64Wrap(uwpMod.encodeDeviceCapabilities(caps), MAX_BASE64_CHARS);
    return enqueueBase64Tx(b64);
  }

  function handleIncomingMessage(rawMsg, overrideNowMs) {
    if (!started) return { ok: false, error: 'bridge_stopped' };
    var ts = typeof overrideNowMs === 'number' ? overrideNowMs : nowFn();
    var b64 = ioMod.extractIncomingBase64(rawMsg);
    if (!b64 || b64.length > MAX_BASE64_CHARS) {
      stats.droppedFrames += 1;
      return { ok: false, error: 'invalid_base64_wrap' };
    }
    var res = fsm.handleBase64Message(b64, ts);
    if (!res || !res.ok) {
      stats.droppedFrames += 1;
      return res || { ok: false, error: 'decode_error' };
    }
    stats.rxFrames += 1;
    var vm = fsm.getViewModel();
    bright.apply(platform, vm.screenPolicy, vm.phase, ts);
    if (onViewUpdate) onViewUpdate(vm, ts);
    return res;
  }

  function safeUnregister(client) {
    if (client && typeof client.unregisterReceiver === 'function') {
      try {
        client.unregisterReceiver({ onSuccess: function () {}, onFailure: function () {} });
      } catch (_e) {}
    }
  }

  function start() {
    if (started) return;
    sessionEpoch += 1;
    var myEpoch = sessionEpoch;
    started = true;
    platform = ioMod.resolvePlatform(cfg.platform);
    bright.reset();
    var vm0 = fsm.getViewModel();
    bright.apply(platform, vm0.screenPolicy, vm0.phase, nowFn());

    var client = platform.p2pClient;
    if (!client || typeof client.registerReceiver !== 'function') {
      receiverRegistered = false;
      if (onRegistered) onRegistered(false);
      return;
    }
    if (typeof client.setPeerPkgName === 'function') {
      try { client.setPeerPkgName(peerPkgName); } catch (_e1) {}
    }
    if (typeof client.setPeerFingerPrint === 'function') {
      try { client.setPeerFingerPrint(peerFingerPrint); } catch (_e2) {}
    }
    try {
      client.registerReceiver({
        onSuccess: function () {
          if (!started || myEpoch !== sessionEpoch) {
            var activeClient = started && platform ? platform.p2pClient : null;
            if (client !== activeClient) safeUnregister(client);
            return;
          }
          receiverRegistered = true;
          sendDeviceCapabilities();
          if (onRegistered) onRegistered(true);
        },
        onFailure: function () {
          if (!started || myEpoch !== sessionEpoch) return;
          receiverRegistered = false;
          if (onRegistered) onRegistered(false);
        },
        onReceiveMessage: function (data) {
          if (!started || myEpoch !== sessionEpoch) return;
          handleIncomingMessage(data, nowFn());
        }
      });
    } catch (_eReg) {
      if (!started || myEpoch !== sessionEpoch) return;
      receiverRegistered = false;
      if (onRegistered) onRegistered(false);
    }
  }

  function tick(nowMs) {
    var ts = typeof nowMs === 'number' ? nowMs : nowFn();
    var res = fsm.tick(ts);
    var vm = fsm.getViewModel();
    bright.apply(platform, vm.screenPolicy, vm.phase, ts);
    if (onViewUpdate) onViewUpdate(vm, ts);
    return res;
  }

  function triggerTemporaryWake(durationMs, nowMs) {
    var ts = typeof nowMs === 'number' ? nowMs : nowFn();
    var span = typeof durationMs === 'number' && durationMs > 0 ? durationMs : 4000;
    bright.wakeUntil(ts + span);
    var vm = fsm.getViewModel();
    bright.apply(platform, vm.screenPolicy, vm.phase, ts);
  }

  function stop() {
    sessionEpoch += 1;
    started = false;
    bright.reset();
    clearUnlockTimer();
    isTransferring = false;
    txQueue = [];
    stats.queuedTx = 0;
    bright.apply(platform, { keepScreenOn: false, dimmed: false, powerMode: 'AUTO_ECO' }, 'IDLE', nowFn());
    if (platform && platform.p2pClient && receiverRegistered) {
      safeUnregister(platform.p2pClient);
    }
    receiverRegistered = false;
    fsm.destroy();
  }

  return {
    start: start,
    stop: stop,
    tick: tick,
    handleIncomingMessage: handleIncomingMessage,
    sendDeviceCapabilities: sendDeviceCapabilities,
    triggerTemporaryWake: triggerTemporaryWake,
    fsm: fsm,
    getViewModel: function () { return fsm.getViewModel(); },
    getStats: function () {
      return {
        rxFrames: stats.rxFrames, txFrames: stats.txFrames, txFailed: stats.txFailed,
        droppedFrames: stats.droppedFrames, forceUnlocks: stats.forceUnlocks,
        queuedTx: stats.queuedTx, receiverRegistered: receiverRegistered
      };
    }
  };
}

module.exports = {
  FORCE_UNLOCK_MS: FORCE_UNLOCK_MS,
  MAX_BASE64_CHARS: MAX_BASE64_CHARS,
  BRIGHTNESS_NORMAL: ioMod.BRIGHTNESS_NORMAL,
  BRIGHTNESS_DIM: ioMod.BRIGHTNESS_DIM,
  BRIGHTNESS_OLED_SLEEP: ioMod.BRIGHTNESS_OLED_SLEEP,
  createP2pBridge: createP2pBridge
};
