'use strict';
// R3 Round-2 regression tests covering all BLOCKER, MAJOR, and MINOR findings.

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');

var ioMod = require('../shared/platform_io.js');
var bridgeMod = require('../shared/p2p_bridge.js');
var navPageMod = require('../shared/pages/nav_page.js');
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
  var fakeCtx = {
    fillStyle: '', strokeStyle: '', lineWidth: 1,
    fillRect: function () { draws += 1; },
    beginPath: function () {}, moveTo: function () {}, lineTo: function () {},
    closePath: function () {}, arc: function () {}, stroke: function () {}, fill: function () {}
  };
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
  page.$refs = { navCanvas: { getContext: function () { return fakeCtx; } } };
  page.onInit();
  page.onReady();
  timers.fireByDelay(200);
  receiver.onReceiveMessage({ data: h.encodeNav02B64(1, 250, 0x81, 0) });
  receiver.onReceiveMessage({ data: h.encodeVec03B64(2, 12) });
  assert.equal(draws, 1);

  // Rotate triggers canvas resize -> schedules 32ms post-layout-flush repaint
  now += 1000;
  page.onRotateScreen();
  var drawsAfterRot = draws;
  assert.equal(timers.fireByDelay(32), 1);
  assert.equal(draws, drawsAfterRot + 1);

  // onHide stops drawing while hidden and resets 1 Hz throttle so quick onShow (<1000ms) repaints
  page.onHide();
  draws = 0;
  now += 100;
  receiver.onReceiveMessage({ data: h.encodeVec03B64(3, 12) });
  assert.equal(draws, 0);

  now += 150; // Total 250 ms < 1000 ms since last draw before onHide
  page.onShow();
  assert.equal(draws, 1);
  page.onDestroy();
});

test('MAJOR 8 (bridge): onScreenPolicyChange uses live nowFn() instead of stale lastNowMs after wake expiry', function () {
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
  brWake.fsm.cyclePowerMode(); // DIM_SLEEP (40)
  brWake.triggerTemporaryWake(4000, 10000); // Wake -> 180 until 14000
  assert.equal(brightLog[brightLog.length - 1], 180);
  brightNow = 15000; // Expired without any tick/frame
  brWake.fsm.cyclePowerMode(); // TRUE_BLACK_OLED -> reads live nowFn()=15000 -> 5
  assert.equal(brightLog[brightLog.length - 1], 5);
  brWake.stop();
});
