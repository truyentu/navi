'use strict';
// R3 Round-2 regression tests covering all BLOCKER, MAJOR, and MINOR findings.

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');

var ioMod = require('../shared/platform_io.js');
var bridgeMod = require('../shared/p2p_bridge.js');
var navPageMod = require('../shared/pages/nav_page.js');
var uwpMod = require('../shared/generated/uwp.js');
var h = require('./test_helpers.js');

var LITE_ROOT = path.resolve(__dirname, '..');

test('BLOCKER 3: static @system requires, wearEngine.default unwrap, onSendProgress & brightness retry/reset', function () {
  var ioSrc = fs.readFileSync(path.join(LITE_ROOT, 'shared', 'platform_io.js'), 'utf8');
  assert.equal(/require\s*\(\s*[^'"]/.test(ioSrc), false, 'must not use dynamic require(modName)');
  assert.ok(ioSrc.indexOf("require('@system.vibrator')") >= 0);
  assert.ok(ioSrc.indexOf("require('@system.brightness')") >= 0);

  function FakeP2p() { this.id = 'unwrapped'; }
  function FakeMsg() {}
  function FakeBld() {}
  var res = ioMod.resolvePlatform({
    wearEngine: { default: { P2pClient: FakeP2p, Message: FakeMsg, Builder: FakeBld } }
  });
  assert.equal(res.p2pClient.id, 'unwrapped');
  assert.equal(res.Message, FakeMsg);
  assert.equal(res.Builder, FakeBld);

  // Brightness driver must NOT cache thrown native calls and MUST clear cache on reset()
  var failFirst = true;
  var keepCalls = [];
  var valCalls = [];
  var drv = ioMod.createBrightnessDriver();
  var fakePlat = {
    brightness: {
      setKeepScreenOn: function (c) {
        if (failFirst) { failFirst = false; throw new Error('ipc_busy'); }
        keepCalls.push(c.keepScreenOn);
      },
      setValue: function (c) { valCalls.push(c.value); }
    }
  };
  var pol = { keepScreenOn: true, dimmed: false, powerMode: 'ALWAYS_ON' };
  drv.apply(fakePlat, pol, 'NAVIGATING', 1000);
  assert.equal(keepCalls.length, 0);
  drv.apply(fakePlat, pol, 'NAVIGATING', 2000);
  assert.deepEqual(keepCalls, [true]);
  drv.reset();
  drv.apply(fakePlat, pol, 'NAVIGATING', 3000);
  assert.deepEqual(keepCalls, [true, true]);
  assert.equal(valCalls.length, 2);
});

test('MAJOR 5: repeated onInit() without onDestroy() tears down prior bootCtrl & bridge cleanly', function () {
  var now = 1000;
  var timers = h.makeVirtualTimers(function () { return now; });
  var regCount = 0;
  var unregCount = 0;
  var lastPkg = '';
  var lastFp = '';
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    peerPkgName: 'vn.navi.custom', peerFingerPrint: 'CUSTOM_FP_123',
    timers: timers, nowFn: function () { return now; },
    platform: {
      p2pClient: {
        setPeerPkgName: function (p) { lastPkg = p; },
        setPeerFingerPrint: function (f) { lastFp = f; },
        registerReceiver: function (cb) { regCount += 1; cb.onSuccess(); },
        unregisterReceiver: function () { unregCount += 1; },
        send: function (_m, cb) {
          assert.equal(typeof cb.onSendProgress, 'function');
          cb.onSendResult(207);
        }
      }
    }
  });

  page.onInit();
  page.onReady();
  timers.fireByDelay(200);
  assert.equal(regCount, 1);
  assert.equal(lastPkg, 'vn.navi.custom');
  assert.equal(lastFp, 'CUSTOM_FP_123');
  assert.equal(page.bootSplashVisible, false);

  // Re-enter onInit() directly WITHOUT onDestroy() -> must not hang splash or leak old bridge
  page.onInit();
  assert.equal(unregCount, 1);
  assert.equal(page.bootSplashVisible, true);
  page.onReady();
  timers.fireByDelay(200);
  assert.equal(regCount, 2);
  assert.equal(page.bootSplashVisible, false);

  page.onDestroy();
  assert.equal(timers.activeTimeouts(), 0);
  assert.equal(timers.activeIntervals(), 0);
});

test('MAJOR 6: sessionEpoch isolates stop()->start() races & handleIncomingMessage rejects when stopped', function () {
  var now = 1000;
  var timers = h.makeVirtualTimers(function () { return now; });
  var regCbs = [];
  var sendCbs = [];
  var br = bridgeMod.createP2pBridge({
    archetype: 'RECT', timers: timers, nowFn: function () { return now; },
    platform: {
      p2pClient: {
        registerReceiver: function (cb) { regCbs.push(cb); },
        unregisterReceiver: function () {},
        send: function (_m, cb) { sendCbs.push(cb); }
      }
    }
  });

  // Stopped before start(): reject incoming message cleanly
  assert.deepEqual(br.handleIncomingMessage({ data: h.encodeNav02B64(1, 200, 0x81, 0) }), {
    ok: false, error: 'bridge_stopped'
  });

  // Session 1 starts, succeeds, sends 1st TX (held in-flight)
  br.start();
  regCbs[0].onSuccess();
  assert.equal(sendCbs.length, 1);
  var staleUnlockTimerCount = timers.timeouts.length;

  // Cycle stop() -> start() (Session 2)
  br.stop();
  assert.deepEqual(br.handleIncomingMessage({ data: h.encodeNav02B64(2, 200, 0x81, 0) }), {
    ok: false, error: 'bridge_stopped'
  });

  br.start();
  regCbs[1].onSuccess();
  assert.equal(sendCbs.length, 2);
  br.fsm.reportSpeedCam(); // Queued behind Session 2's in-flight TX
  assert.equal(sendCbs.length, 2);

  // Stale callbacks from Session 1 arrive late -> MUST NOT break Session 2
  regCbs[0].onFailure();
  assert.equal(br.getStats().receiverRegistered, true);
  regCbs[0].onReceiveMessage({ data: h.encodeNav02B64(3, 180, 0x81, 0) });
  assert.equal(br.getStats().rxFrames, 0);
  sendCbs[0].onSendResult(207);
  assert.equal(br.getStats().txFrames, 0);
  assert.equal(sendCbs.length, 2); // Session 2's 1-in-flight lock intact

  // Force stale Session-1 unlock callback manually -> must be no-op
  timers.timeouts[staleUnlockTimerCount - 1].fn();
  assert.equal(br.getStats().forceUnlocks, 0);
  assert.equal(sendCbs.length, 2);

  // Session 2 completes normally
  sendCbs[1].onSendResult(207);
  assert.equal(br.getStats().txFrames, 1);
  assert.equal(sendCbs.length, 3);
  br.stop();
});

test('MAJOR 7: paintCanvas skips when hidden, schedules post-resize repaint & resets throttle onHide', function () {
  var now = 20000;
  var timers = h.makeVirtualTimers(function () { return now; });
  var draws = 0;
  var receiver = null;
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    timers: timers, nowFn: function () { return now; },
    platform: {
      p2pClient: {
        registerReceiver: function (cb) { receiver = cb; cb.onSuccess(); },
        send: function (_m, cb) { cb.onSendResult(207); }
      }
    }
  });
  page.$refs = { navCanvas: { getContext: function () { return h.makeNoopCanvasCtx(function () { draws += 1; }); } } };
  page.onInit();
  page.onReady();
  timers.fireByDelay(200);
  receiver.onReceiveMessage({ data: h.encodeNav02B64(1, 250, 0x81, 0) });
  receiver.onReceiveMessage({ data: h.encodeVec03B64(2, 12) });
  assert.equal(draws, 1);

  now += 1000;
  page.onRotateScreen();
  var drawsAfterRot = draws;
  assert.equal(timers.fireByDelay(32), 1);
  assert.equal(draws, drawsAfterRot + 1);

  page.onHide();
  draws = 0;
  now += 100;
  receiver.onReceiveMessage({ data: h.encodeVec03B64(3, 12) });
  assert.equal(draws, 0);

  now += 150;
  page.onShow();
  assert.equal(draws, 1);
  page.onDestroy();
});

test('MAJOR 8 (bridge) & R3 audit: live nowFn(), shared-client stale onSuccess, null p2pClient, async fail & remount', function () {
  var brightNow = 10000;
  var brightLog = [];
  var brWake = bridgeMod.createP2pBridge({
    archetype: 'RECT', nowFn: function () { return brightNow; },
    platform: {
      p2pClient: { registerReceiver: function (cb) { cb.onSuccess(); }, send: function (_m, cb) { cb.onSendResult(207); } },
      brightness: { setKeepScreenOn: function () {}, setValue: function (c) { brightLog.push(c.value); } }
    }
  });
  brWake.start();
  brWake.handleIncomingMessage({ data: h.encodeNav02B64(1, 200, 0x81, 0) }, 10000);
  brWake.fsm.cyclePowerMode();
  brWake.triggerTemporaryWake(4000, 10000);
  assert.equal(brightLog[brightLog.length - 1], 180);
  brightNow = 15000;
  brWake.fsm.cyclePowerMode();
  assert.equal(brightLog[brightLog.length - 1], 5);
  brWake.stop();

  var regCbs = [];
  var unregCalls = 0;
  var brightCalls = 0;
  var sharedClient = {
    registerReceiver: function (cb) { regCbs.push(cb); },
    unregisterReceiver: function () { unregCalls += 1; },
    send: function (_m, cb) { cb.onSendResult(207); }
  };
  var br = bridgeMod.createP2pBridge({
    archetype: 'RECT',
    platform: {
      p2pClient: sharedClient,
      brightness: { setKeepScreenOn: function () { brightCalls += 1; }, setValue: function () {} }
    }
  });
  br.start();
  br.stop();
  var bBefore = brightCalls;
  br.start();
  assert.ok(brightCalls > bBefore);
  regCbs[1].onSuccess();
  regCbs[0].onSuccess(); // Late Session-1 must NOT unregister Session-2 on sharedClient
  assert.equal(unregCalls, 0);
  assert.equal(br.getStats().receiverRegistered, true);
  br.stop();
  assert.equal(unregCalls, 1);

  function GlobalP2p() { this.leaked = true; }
  global.P2pClient = GlobalP2p;
  try { assert.equal(ioMod.resolvePlatform({ p2pClient: null }).p2pClient, null); } finally { delete global.P2pClient; }

  var asyncCalls = 0;
  var drv = ioMod.createBrightnessDriver();
  var platFail = {
    brightness: {
      setKeepScreenOn: function (c) { asyncCalls += 1; if (asyncCalls === 1 && c.fail) c.fail(); },
      setValue: function () {}
    }
  };
  var pol = { keepScreenOn: true, dimmed: false, powerMode: 'ALWAYS_ON' };
  drv.apply(platFail, pol, 'NAVIGATING', 1000);
  drv.apply(platFail, pol, 'NAVIGATING', 2000);
  assert.equal(asyncCalls, 2);

  var now = 40000;
  var timers = h.makeVirtualTimers(function () { return now; });
  var draws = 0;
  var rx = null;
  var ctx = h.makeNoopCanvasCtx(function () { draws += 1; });
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', timers: timers, nowFn: function () { return now; },
    platform: { p2pClient: { registerReceiver: function (cb) { rx = cb; cb.onSuccess(); }, send: function (_m, cb) { cb.onSendResult(207); } } }
  });
  page.$refs = { navCanvas: { getContext: function () { return ctx; } } };
  page.onInit();
  page.runDeferredBoot();
  assert.equal(page.bootSplashVisible, false);
  var navFrame = h.encodeNav02B64(1, 220, 0x81, 5, 'Lê Lợi', 20);
  assert.equal(uwpMod.decodeBase64Frame(navFrame, 1024).hapticCode, 5);
  rx.onReceiveMessage({ data: navFrame });
  page.onHide();
  page.$refs = {};
  draws = 0;
  now += 500;
  page.onShow();
  assert.equal(draws, 0);
  page.$refs = { navCanvas: { getContext: function () { return ctx; } } };
  assert.equal(timers.fireByDelay(32), 1);
  assert.equal(draws, 1);
  page.onDestroy();
});
