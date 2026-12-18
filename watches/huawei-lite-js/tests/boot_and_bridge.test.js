'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var path = require('node:path');
var cp = require('node:child_process');

var bootMod = require('../shared/boot.js');
var bridgeMod = require('../shared/p2p_bridge.js');
var uwpMod = require('../shared/generated/uwp.js');

var REPO_ROOT = path.resolve(__dirname, '..', '..', '..');
var MOCK_PHONE = path.join(REPO_ROOT, 'sim-mock', 'navi-mock-phone', 'mock_phone.py');

function makeFakeTimers() {
  var nextId = 1;
  var pending = [];
  return {
    pending: pending,
    setTimeout: function (fn, ms) {
      var id = nextId;
      nextId += 1;
      pending.push({ id: id, fn: fn, ms: ms, cleared: false });
      return id;
    },
    clearTimeout: function (id) {
      for (var i = 0; i < pending.length; i += 1) {
        if (pending[i].id === id) pending[i].cleared = true;
      }
    },
    fireByDelay: function (ms) {
      var fired = 0;
      var snapshotLen = pending.length;
      for (var i = 0; i < snapshotLen; i += 1) {
        if (!pending[i].cleared && pending[i].ms === ms) {
          pending[i].cleared = true;
          fired += 1;
          pending[i].fn();
        }
      }
      return fired;
    },
    activeCount: function () {
      var n = 0;
      for (var i = 0; i < pending.length; i += 1) {
        if (!pending[i].cleared) n += 1;
      }
      return n;
    }
  };
}

function makeMockPlatform(opts) {
  var cfg = opts || {};
  var sent = [];
  var sendCbs = [];
  var keepOnCalls = [];
  var brightVals = [];
  var vibCalls = [];
  var peerPkg = '';
  var peerFp = '';
  var receiver = null;
  var registerCount = 0;
  var unregisterCount = 0;
  var pingCount = 0;

  var p2pClient = {
    setPeerPkgName: function (pkg) { peerPkg = pkg; },
    setPeerFingerPrint: function (fp) { peerFp = fp; },
    ping: function () { pingCount += 1; },
    registerReceiver: function (cb) {
      registerCount += 1;
      receiver = cb;
      if (cfg.throwRegister) throw new Error('sdk_register_boom');
      if (cfg.failRegister) {
        if (cb && cb.onFailure) cb.onFailure();
        return;
      }
      if (!cfg.deferRegisterSuccess && cb && cb.onSuccess) cb.onSuccess();
    },
    unregisterReceiver: function (cb) {
      unregisterCount += 1;
      receiver = null;
      if (cb && cb.onSuccess) cb.onSuccess();
    },
    send: function (msg, cb) {
      sent.push(msg);
      sendCbs.push(cb);
      if (!cfg.holdSendCallbacks && cb) {
        if (cb.onSendResult) cb.onSendResult({ code: 207 });
        else if (cb.onSuccess) cb.onSuccess();
      }
    }
  };

  return {
    p2pClient: p2pClient,
    sent: sent,
    sendCbs: sendCbs,
    keepOnCalls: keepOnCalls,
    brightVals: brightVals,
    vibCalls: vibCalls,
    getPeerPkg: function () { return peerPkg; },
    getPeerFp: function () { return peerFp; },
    getRegisterCount: function () { return registerCount; },
    getUnregisterCount: function () { return unregisterCount; },
    getPingCount: function () { return pingCount; },
    deliverMessage: function (payload) {
      if (receiver && receiver.onReceiveMessage) receiver.onReceiveMessage(payload);
    },
    vibrator: { vibrate: function (c) { vibCalls.push(c.mode); } },
    brightness: {
      setKeepScreenOn: function (c) { keepOnCalls.push(Boolean(c.keepScreenOn)); },
      setValue: function (c) { brightVals.push(c.value); }
    }
  };
}

test('Safe-Boot schedules P2pClient via setTimeout(200), never runs sync I/O, auto-clears splash at 3s', function () {
  var timers = makeFakeTimers();
  var started = 0;
  var splashChanges = [];
  var t0 = Date.now();
  var controller = bootMod.createSafeBootController({
    timers: timers,
    onRegisterP2p: function () { started += 1; },
    onSplashStateChange: function (visible, reason) { splashChanges.push({ visible: visible, reason: reason }); }
  });

  // Synchronous schedule must finish < 50 ms and must NOT invoke P2pClient registration immediately
  controller.schedule();
  assert.ok(Date.now() - t0 < 50);
  assert.equal(started, 0);
  assert.equal(controller.isSplashVisible(), true);
  assert.equal(timers.pending.length, 2);
  assert.equal(timers.pending[0].ms, 200);
  assert.equal(timers.pending[1].ms, 3000);

  // At 200 ms: P2pClient registration fires
  assert.equal(timers.fireByDelay(200), 1);
  assert.equal(started, 1);
  assert.equal(controller.isBootCompleted(), true);

  // At 3000 ms (boot_timeout): splash auto-exits even if phone never responded
  assert.equal(timers.fireByDelay(3000), 1);
  assert.equal(controller.isSplashVisible(), false);
  assert.equal(splashChanges[splashChanges.length - 1].reason, 'boot_timeout');
  controller.destroy();
  assert.equal(timers.activeCount(), 0);
});

test('Safe-Boot catches synchronous SDK failure and cancels timers on early destroy()', function () {
  var timers = makeFakeTimers();
  var errors = [];
  var c1 = bootMod.createSafeBootController({
    timers: timers,
    onRegisterP2p: function () { throw new Error('wearengine_missing'); },
    onBootError: function (msg) { errors.push(msg); }
  });
  c1.schedule();
  timers.fireByDelay(200);
  assert.equal(errors.length, 1);
  assert.equal(c1.isSplashVisible(), false);
  c1.destroy();

  var timers2 = makeFakeTimers();
  var called = 0;
  var c2 = bootMod.createSafeBootController({
    timers: timers2,
    onRegisterP2p: function () { called += 1; }
  });
  c2.schedule();
  c2.destroy();
  timers2.fireByDelay(200);
  timers2.fireByDelay(3000);
  assert.equal(called, 0);
  assert.equal(timers2.activeCount(), 0);
});

test('p2p_bridge registers P2pClient lazily, sends 0x01 Fit5/Round caps, 0 sync ping, replays mock_phone BASE64_WRAP', function () {
  var plat = makeMockPlatform();
  var updates = 0;
  var br = bridgeMod.createP2pBridge({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    peerPkgName: 'vn.navi.mobile', peerFingerPrint: 'NAVI2_SHA256_FP',
    platform: plat,
    onViewUpdate: function () { updates += 1; }
  });

  // Before start(): zero P2P calls
  assert.equal(plat.getRegisterCount(), 0);
  assert.equal(plat.getPingCount(), 0);
  assert.equal(plat.sent.length, 0);

  br.start();
  assert.equal(plat.getRegisterCount(), 1);
  assert.equal(plat.getPingCount(), 0);
  assert.equal(plat.getPeerPkg(), 'vn.navi.mobile');
  assert.equal(plat.getPeerFp(), 'NAVI2_SHA256_FP');
  assert.equal(plat.sent.length, 1);

  // Verify initial 0x01 Fit 5 DeviceCapabilities payload
  var capsFrame = uwpMod.decodeBase64Frame(plat.sent[0].data || plat.sent[0], 1024);
  assert.equal(capsFrame.msgType, 0x01);
  assert.equal(capsFrame.vendorId, 3);
  assert.equal(capsFrame.formFactor, 1);
  assert.equal(capsFrame.screenW, 408);
  assert.equal(capsFrame.screenH, 480);
  assert.equal(capsFrame.capFlags, 0xF9);
  assert.equal(capsFrame.maxVectorPts, 45);

  // Reject corrupt & oversized BASE64_WRAP cleanly without crashing
  var badRes = br.handleIncomingMessage({ data: '!!!invalid_base64!!!' }, 2000);
  assert.equal(badRes.ok, false);
  var huge = '';
  for (var i = 0; i < 1100; i += 1) huge += 'A';
  assert.equal(br.handleIncomingMessage(huge, 2100).ok, false);
  assert.equal(br.getStats().droppedFrames, 2);

  // Replay full live mock_phone.py --mode trip --encoding BASE64_WRAP
  var raw = cp.execFileSync('python', [MOCK_PHONE, '--mode', 'trip', '--encoding', 'BASE64_WRAP', '--format', 'jsonl'], {
    cwd: REPO_ROOT, encoding: 'utf8'
  });
  var ts = 10000;
  raw.trim().split(/\r?\n/).forEach(function (line) {
    ts += 1000;
    plat.deliverMessage({ data: JSON.parse(line).data });
  });
  var vm = br.getViewModel();
  assert.equal(vm.phase, 'NAVIGATING');
  assert.equal(vm.streetText, '189/11 Hoàng Cầm, Thủ Đức');
  assert.equal(vm.vectorScene.route.length, 45);
  assert.equal(vm.callAlert.visible, true);
  assert.ok(updates > 0);

  br.stop();
  assert.equal(plat.getUnregisterCount(), 1);
  assert.equal(plat.keepOnCalls[plat.keepOnCalls.length - 1], false);
  assert.equal(plat.brightVals[plat.brightVals.length - 1], 180);
});

test('p2p_bridge enforces 1-in-flight TX queue with 1500ms force-unlock and 4-mode brightness policy', function () {
  var timers = makeFakeTimers();
  var plat = makeMockPlatform({ holdSendCallbacks: true });
  var br = bridgeMod.createP2pBridge({
    archetype: 'ROUND', screenW: 466, screenH: 466, cornerRadiusPx: 233,
    platform: plat, timers: timers
  });
  br.start();
  // First TX (0x01 Round capabilities) is in flight
  assert.equal(plat.sent.length, 1);
  var roundCaps = uwpMod.decodeBase64Frame(plat.sent[0].data || plat.sent[0], 1024);
  assert.equal(roundCaps.screenW, 466);
  assert.equal(roundCaps.capFlags, 0x79);

  // Queue 2 watch events while 1st TX is still in flight -> must NOT fire concurrently
  br.fsm.reportSpeedCam();
  br.fsm.cycleWatchStyle(5000);
  assert.equal(plat.sent.length, 1);
  assert.equal(br.getStats().queuedTx, 2);

  // Callback 207 completes 1st TX -> drains 2nd TX immediately
  plat.sendCbs[0].onSendResult({ code: 207 });
  assert.equal(plat.sent.length, 2);
  assert.equal(br.getStats().txFrames, 1);

  // Lost callback on 2nd TX -> force-unlock timer (1500 ms) unlocks and sends 3rd TX
  assert.equal(timers.fireByDelay(1500), 1);
  assert.equal(plat.sent.length, 3);
  assert.equal(br.getStats().forceUnlocks, 1);

  // Verify 4 power modes brightness: AUTO_ECO -> DIM_SLEEP (40) -> TRUE_BLACK_OLED (5) -> ALWAYS_ON (180)
  br.handleIncomingMessage({
    data: uwpMod.encodeBase64Wrap(uwpMod.decodeBase64(cp.execFileSync('python', [
      MOCK_PHONE, '--mode', 'trip', '--encoding', 'BASE64_WRAP', '--format', 'jsonl'
    ], { cwd: REPO_ROOT, encoding: 'utf8' }).trim().split(/\r?\n/)[1] && JSON.parse(cp.execFileSync('python', [
      MOCK_PHONE, '--mode', 'trip', '--encoding', 'BASE64_WRAP', '--format', 'jsonl'
    ], { cwd: REPO_ROOT, encoding: 'utf8' }).trim().split(/\r?\n/)[1]).data), 1024)
  }, 6000);
  br.fsm.cyclePowerMode(); // DIM_SLEEP
  assert.equal(plat.brightVals[plat.brightVals.length - 1], 40);
  br.fsm.cyclePowerMode(); // TRUE_BLACK_OLED
  assert.equal(plat.brightVals[plat.brightVals.length - 1], 5);
  assert.equal(plat.keepOnCalls[plat.keepOnCalls.length - 1], false);
  br.fsm.cyclePowerMode(); // ALWAYS_ON
  assert.equal(plat.brightVals[plat.brightVals.length - 1], 180);
  assert.equal(plat.keepOnCalls[plat.keepOnCalls.length - 1], true);

  br.stop();
});
