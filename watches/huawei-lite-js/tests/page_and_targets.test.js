'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');

var navPageMod = require('../shared/pages/nav_page.js');
var uwpMod = require('../shared/generated/uwp.js');

var LITE_ROOT = path.resolve(__dirname, '..');
var RECT_DIR = path.join(LITE_ROOT, 'targets', 'entry-rect', 'src', 'main');
var ROUND_DIR = path.join(LITE_ROOT, 'targets', 'entry-round', 'src', 'main');

function makeFakeTimers() {
  var nextId = 1;
  var timeouts = [];
  var intervals = [];
  return {
    timeouts: timeouts,
    intervals: intervals,
    setTimeout: function (fn, ms) {
      var id = nextId; nextId += 1;
      timeouts.push({ id: id, fn: fn, ms: ms, cleared: false });
      return id;
    },
    clearTimeout: function (id) {
      for (var i = 0; i < timeouts.length; i += 1) {
        if (timeouts[i].id === id) timeouts[i].cleared = true;
      }
    },
    setInterval: function (fn, ms) {
      var id = nextId; nextId += 1;
      intervals.push({ id: id, fn: fn, ms: ms, cleared: false });
      return id;
    },
    clearInterval: function (id) {
      for (var i = 0; i < intervals.length; i += 1) {
        if (intervals[i].id === id) intervals[i].cleared = true;
      }
    },
    fireTimeouts: function (ms) {
      var snap = timeouts.length;
      for (var i = 0; i < snap; i += 1) {
        if (!timeouts[i].cleared && timeouts[i].ms === ms) {
          timeouts[i].cleared = true;
          timeouts[i].fn();
        }
      }
    },
    activeIntervalCount: function () {
      var c = 0;
      for (var i = 0; i < intervals.length; i += 1) {
        if (!intervals[i].cleared) c += 1;
      }
      return c;
    }
  };
}

function makeMockEnv() {
  var sent = [];
  var registerCount = 0;
  var pingCount = 0;
  var receiver = null;
  var canvasDraws = 0;
  var fakeCtx = {
    fillStyle: '', strokeStyle: '', lineWidth: 1,
    fillRect: function () { canvasDraws += 1; },
    beginPath: function () {}, moveTo: function () {}, lineTo: function () {},
    closePath: function () {}, arc: function () {}, stroke: function () {}, fill: function () {}
  };
  return {
    sent: sent,
    getRegisterCount: function () { return registerCount; },
    getPingCount: function () { return pingCount; },
    getCanvasDraws: function () { return canvasDraws; },
    deliver: function (b64) { if (receiver && receiver.onReceiveMessage) receiver.onReceiveMessage({ data: b64 }); },
    refs: { navCanvas: { getContext: function () { return fakeCtx; } } },
    platform: {
      p2pClient: {
        setPeerPkgName: function () {},
        setPeerFingerPrint: function () {},
        ping: function () { pingCount += 1; },
        registerReceiver: function (cb) { registerCount += 1; receiver = cb; if (cb && cb.onSuccess) cb.onSuccess(); },
        unregisterReceiver: function () { receiver = null; },
        send: function (msg, cb) { sent.push(msg.data || msg); if (cb && cb.onSendResult) cb.onSendResult({ code: 207 }); }
      },
      vibrator: { vibrate: function () {} },
      brightness: { setKeepScreenOn: function () {}, setValue: function () {} }
    }
  };
}

function encodeNav02B64(seq, distM, flags, zoneFlags, street) {
  var bytes = [];
  var sBytes = Buffer.from(street || 'Lê Lợi', 'utf8');
  bytes.push(0xA1, 0x02, seq & 0xFF, flags & 0xFF);
  bytes.push(10, 0, 232, 3, 144, 1, 50, 0, 0, 0, 3, 0);
  bytes.push(distM & 0xFF, (distM >>> 8) & 0xFF, (distM >>> 16) & 0xFF, (distM >>> 24) & 0xFF);
  bytes.push(12, 0, 45, 0, 90, 0, 0, 1, zoneFlags & 0xFF, sBytes.length);
  for (var i = 0; i < sBytes.length; i += 1) bytes.push(sBytes[i]);
  bytes.push(uwpMod.crc8Ccitt(bytes, bytes.length));
  return uwpMod.encodeBase64Wrap(bytes, 1024);
}

function encodeCall06B64(seq, callId, flags, caller) {
  var cBytes = Buffer.from(caller || 'Minh Anh', 'utf8');
  var bytes = [0xA1, 0x06, seq & 0xFF, flags & 0xFF, callId & 0xFF, (callId >>> 8) & 0xFF, 1, cBytes.length];
  for (var i = 0; i < cBytes.length; i += 1) bytes.push(cBytes[i]);
  bytes.push(uwpMod.crc8Ccitt(bytes, bytes.length));
  return uwpMod.encodeBase64Wrap(bytes, 1024);
}

test('DevEco 3.1 configs, build-profile.json5, entry-rect/entry-round files and filtered tokens obey M13 contracts', function () {
  var bpText = fs.readFileSync(path.join(LITE_ROOT, 'build-profile.json5'), 'utf8');
  assert.equal(bpText.indexOf('compileSdkVersion'), -1);
  assert.equal(bpText.indexOf('60101024'), -1);
  assert.equal(bpText.indexOf('480*408'), -1);
  assert.ok(bpText.indexOf('entry-rect') >= 0 && bpText.indexOf('entry-round') >= 0);

  var rectCfg = JSON.parse(fs.readFileSync(path.join(RECT_DIR, 'config.json'), 'utf8'));
  var roundCfg = JSON.parse(fs.readFileSync(path.join(ROUND_DIR, 'config.json'), 'utf8'));
  assert.equal(rectCfg.app.apiVersion.compatible, 6);
  assert.equal(rectCfg.app.apiVersion.target, 6);
  assert.deepEqual(rectCfg.module.deviceType, ['liteWearable']);
  assert.deepEqual(rectCfg.module.distroFilter.screenWindow.value, ['408*480']);
  assert.equal(rectCfg.module.js[0].window.designWidth, 408);

  assert.equal(roundCfg.app.apiVersion.compatible, 6);
  assert.equal(roundCfg.app.apiVersion.target, 6);
  assert.deepEqual(roundCfg.module.deviceType, ['liteWearable']);
  assert.deepEqual(roundCfg.module.distroFilter.screenWindow.value, ['466*466']);
  assert.equal(roundCfg.module.js[0].window.designWidth, 466);

  var rectEntry = require(path.join(RECT_DIR, 'js', 'default', 'pages', 'index', 'index.js'));
  var roundEntry = require(path.join(ROUND_DIR, 'js', 'default', 'pages', 'index', 'index.js'));
  var rectApp = require(path.join(RECT_DIR, 'js', 'default', 'app.js'));
  var roundApp = require(path.join(ROUND_DIR, 'js', 'default', 'app.js'));
  assert.equal(typeof rectEntry.onInit, 'function');
  assert.equal(typeof roundEntry.onInit, 'function');
  assert.equal(typeof rectApp.onCreate, 'function');
  assert.equal(typeof roundApp.onCreate, 'function');

  // Filtered tokens check: 0 .ets / .mc files
  var tokenEntries = fs.readdirSync(path.join(LITE_ROOT, 'shared', 'tokens'));
  assert.ok(tokenEntries.indexOf('tokens_es5.js') >= 0);
  assert.ok(tokenEntries.indexOf('asset_manifest.json') >= 0);
  tokenEntries.forEach(function (n) {
    assert.equal(/\.(ets|mc)$/.test(n), false, 'forbidden M14 token file: ' + n);
  });
});

test('nav_page Safe-Boot <50ms, 200ms P2pClient, 3s splash timeout, non-blocking onBackPress & adaptive timer', function () {
  var timers = makeFakeTimers();
  var env = makeMockEnv();
  var now = 1771300000000;
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    platform: env.platform, timers: timers, nowFn: function () { return now; }
  });
  page.$refs = env.refs;

  var t0 = Date.now();
  page.onInit();
  assert.ok(Date.now() - t0 < 50);
  assert.equal(page.bootSplashVisible, true);
  assert.equal(page.phase, 'IDLE');
  assert.ok(page.lunarLine.indexOf('ÂL ') === 0);
  assert.equal(env.getRegisterCount(), 0);
  assert.equal(env.getPingCount(), 0);
  assert.equal(env.sent.length, 0);

  page.onReady();
  assert.equal(env.getRegisterCount(), 0);
  timers.fireTimeouts(200);
  assert.equal(env.getRegisterCount(), 1);
  assert.equal(env.sent.length, 1);
  assert.equal(page.getTickPeriodMs(), 60000);
  assert.equal(page.onBackPress(), false);

  timers.fireTimeouts(3000);
  assert.equal(page.bootSplashVisible, false);

  // Enter NAVIGATING -> switches timer to 250ms (>=200ms, 4 Hz text countdown)
  env.deliver(encodeNav02B64(1, 320, 0x81, 0, 'Nguyễn Huệ'));
  assert.equal(page.phase, 'NAVIGATING');
  assert.equal(page.getTickPeriodMs(), 250);

  page.onHide();
  assert.equal(page.getTickPeriodMs(), 0);
  page.onShow();
  assert.equal(page.getTickPeriodMs(), 250);

  page.onDestroy();
  assert.equal(timers.activeIntervalCount(), 0);
});

test('nav_page supports 4 styles, 4 rotations, 4 power modes, Auto Eco, Anti-Black-Screen >5s, CallAlert 38% & Rain Lock', function () {
  var timers = makeFakeTimers();
  var env = makeMockEnv();
  var now = 20000;
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    platform: env.platform, timers: timers, nowFn: function () { return now; }
  });
  page.$refs = env.refs;
  page.onInit();
  page.onReady();
  timers.fireTimeouts(200);

  // Active nav (< 800m -> MAP_VISUAL with canvas enabled)
  env.deliver(encodeNav02B64(1, 300, 0x81, 0, 'Võ Văn Kiệt'));
  assert.equal(page.watchStyle, 'MAP_VISUAL');
  assert.equal(page.showCanvas, true);
  assert.equal(page.showBottomBar, true);

  // Anti-Black-Screen > 5s without 0x03 vector -> auto fallback to ARROW_MINIMAL + 0x05 event 19
  now += 5200;
  page.runTick(now);
  assert.equal(page.watchStyle, 'ARROW_MINIMAL');
  assert.equal(page.showCanvas, false);
  var errEvt = uwpMod.decodeBase64Frame(env.sent[env.sent.length - 1], 1024);
  assert.equal(errEvt.msgType, 0x05);
  assert.equal(errEvt.eventType, 19);

  // Cycle remaining styles: LANE_HUD_3D -> RADAR_SPLIT_SPORT -> MAP_VISUAL
  page.onCycleStyle();
  assert.equal(page.watchStyle, 'LANE_HUD_3D');
  assert.equal(page.showCanvas, true);
  page.onCycleStyle();
  assert.equal(page.watchStyle, 'RADAR_SPLIT_SPORT');
  assert.equal(page.showCanvas, true);
  page.onCycleStyle();
  assert.equal(page.watchStyle, 'MAP_VISUAL');

  // Auto Eco long straight > 800m hides vector canvas & sets eco pill
  now += 1000;
  env.deliver(encodeNav02B64(2, 1200, 0x81, 0x40, 'Xa lộ Hà Nội'));
  assert.equal(page.autoEcoPill, true);
  assert.equal(page.showCanvas, false);

  // 4 rotations: 0 -> 90 (landscape) -> 180 -> 270 -> 0
  page.onRotateScreen();
  assert.equal(page.rotationDeg, 90);
  assert.equal(page.isLandscape, true);
  page.onRotateScreen();
  assert.equal(page.rotationDeg, 180);
  assert.equal(page.isLandscape, false);
  page.onRotateScreen();
  assert.equal(page.rotationDeg, 270);
  assert.equal(page.isLandscape, true);
  page.onRotateScreen();
  assert.equal(page.rotationDeg, 0);

  // 4 power modes
  assert.equal(page.powerMode, 'AUTO_ECO');
  page.onCyclePowerMode(); assert.equal(page.powerMode, 'DIM_SLEEP');
  page.onCyclePowerMode(); assert.equal(page.powerMode, 'TRUE_BLACK_OLED');
  page.onCyclePowerMode(); assert.equal(page.powerMode, 'ALWAYS_ON');

  // Step list + Rain Lock hides BOTH 3 bottom buttons and Step List; onBackPress closes step list first
  page.onToggleStepList();
  assert.equal(page.stepListVisible, true);
  assert.equal(page.onBackPress(), true);
  assert.equal(page.stepListVisible, false);
  page.onToggleStepList();
  page.onToggleRainLock();
  assert.equal(page.rainLock, true);
  assert.equal(page.showBottomBar, false);
  assert.equal(page.stepListVisible, false);
  page.onToggleStepList();
  assert.equal(page.stepListVisible, false);

  // 0x06 CallAlert banner 35-40% & Mute event 17
  env.deliver(encodeCall06B64(3, 55, 0x01, 'Trần Thu Hà'));
  assert.equal(page.callVisible, true);
  assert.ok(page.callBannerPct >= 35 && page.callBannerPct <= 40);
  page.onMuteCall();
  var muteEvt = uwpMod.decodeBase64Frame(env.sent[env.sent.length - 1], 1024);
  assert.equal(muteEvt.eventType, 17);

  // Detach != End Trip + Resync
  page.onWatchDetach();
  assert.equal(page.phase, 'NAVIGATING');
  assert.equal(uwpMod.decodeBase64Frame(env.sent[env.sent.length - 1], 1024).eventType, 9);
  page.onResyncTrip();
  assert.equal(uwpMod.decodeBase64Frame(env.sent[env.sent.length - 1], 1024).eventType, 10);

  page.onDestroy();
});
