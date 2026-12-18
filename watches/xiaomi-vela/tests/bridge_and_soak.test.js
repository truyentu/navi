'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');
var cp = require('node:child_process');

var decoder = require('../shared/uwp_decoder.js');
var tripState = require('../shared/trip_state.js');
var velaBridge = require('../shared/vela_bridge.js');
var navPage = require('../shared/views/nav_page.js');

var REPO_ROOT = path.resolve(__dirname, '..', '..', '..');
var MOCK_PHONE = path.join(REPO_ROOT, 'sim-mock', 'navi-mock-phone', 'mock_phone.py');

function makeMockPlatform() {
  var sent = [], fileWrites = [], keepOnCalls = [], brightVals = [], vibCalls = [];
  var conn = {
    onmessage: null, onopen: null, onclose: null, onerror: null,
    getReadyState: function (cb) { if (cb && cb.success) cb.success({ status: 1 }); },
    send: function (req) { sent.push(req.data); if (req.success) req.success(); }
  };
  return {
    sent: sent, fileWrites: fileWrites, keepOnCalls: keepOnCalls,
    brightVals: brightVals, vibCalls: vibCalls, conn: conn,
    interconnect: { instance: function () { return conn; } },
    vibrator: { vibrate: function (cfg) { vibCalls.push(cfg.mode); } },
    brightness: {
      setKeepScreenOn: function (cfg) { keepOnCalls.push(Boolean(cfg.keepScreenOn)); },
      setValue: function (cfg) { brightVals.push(cfg.value); }
    },
    file: {
      writeArrayBuffer: function (req) {
        assert.equal(req.buffer instanceof Uint8Array, true);
        fileWrites.push(req.uri);
        if (req.success) req.success();
      }
    }
  };
}

test('countdown displays exact 0 m at turn arrival without jumping back to anchor', function () {
  var st = tripState.createTripState({ target: 'CAPSULE', nowMs: 1000 });
  st.handleDecodedFrame({
    msgType: 0x02, seq: 1, flags: 0x81, tripId: 42, tsDeltaMs: 1000,
    speedKphX10: 360, speedLimitKph: 50, camType: 0, camDistM: 0,
    maneuverId: 3, roundaboutExit: 0, maneuverDistM: 10, etaMin: 1,
    totalRemHm: 1, headingDeg: 90, hapticCode: 0, nextManeuverId: 14,
    zoneFlags: 0, streetUtf8: 'Lê Lợi',
    stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: false, speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: true },
    zones: { ecoHudMode: false }
  }, 1000);
  st.tick(2000);
  assert.equal(st.getViewModel().displayDistM, 0);
  assert.equal(st.getViewModel().distanceText, '0 m');
});

test('nav_page Safe-Boot <50ms, IDLE uses 60s timer (not 200ms), switches to 5Hz in NAV, pauses onHide', function () {
  var plat = makeMockPlatform();
  var intervals = [];
  var fakeTimers = {
    setTimeout: function () { return 1; }, clearTimeout: function () {},
    setInterval: function (_fn, ms) { var id = intervals.length + 1; intervals.push({ id: id, ms: ms, cleared: false }); return id; },
    clearInterval: function (id) { intervals.forEach(function (it) { if (it.id === id) it.cleared = true; }); }
  };
  var page = navPage.createPageDefinition({ target: 'BANDPRO', platform: plat, deferBoot: true, timers: fakeTimers });
  var t0 = Date.now();
  page.onInit();
  assert.ok(Date.now() - t0 < 50);
  assert.equal(plat.sent.length, 0);
  assert.equal(plat.fileWrites.length, 0);

  page.runDeferredBoot();
  assert.equal(page.getTickPeriodMs(), 60000); // IDLE must NOT run 200ms 5Hz timer!
  var caps = decoder.decodeFromTransport(plat.sent[0], 'hex');
  assert.equal(caps.screenW, 336);
  assert.equal(caps.screenH, 480);

  // Entering NAVIGATING switches to 200ms (5 Hz)
  var navBin = cp.execFileSync('python', [MOCK_PHONE, '--mode', 'trip', '--encoding', 'RAW_BINARY', '--format', 'jsonl'], {
    cwd: REPO_ROOT, encoding: 'utf8'
  }).trim().split(/\r?\n/).map(function (l) { return JSON.parse(l); });
  plat.conn.onmessage({ data: navBin[1].data }, 5000);
  assert.equal(page.getTickPeriodMs(), 200);

  // onHide pauses timer; onShow resumes 200ms
  page.onHide();
  assert.equal(page.getTickPeriodMs(), 0);
  page.onShow();
  assert.equal(page.getTickPeriodMs(), 200);
  page.onDestroy();
  assert.equal(intervals.every(function (it) { return it.cleared; }), true);
});

test('wakeScreenNow turns keepScreenOn on temporarily and restores false on wake=false, IDLE, and stop()', function () {
  var plat = makeMockPlatform();
  var bridge = velaBridge.createVelaBridge({ target: 'CAPSULE', platform: plat });
  bridge.start();
  assert.equal(plat.keepOnCalls[plat.keepOnCalls.length - 1], false);

  // Capsule defaults to TRUE_BLACK_OLED (keepScreenOn=false), wakeScreenNow=true temporarily forces true
  bridge.state.handleDecodedFrame({
    msgType: 0x02, seq: 1, flags: 0xA1, tripId: 10, tsDeltaMs: 1000, speedKphX10: 400, speedLimitKph: 50,
    camType: 0, camDistM: 0, maneuverId: 3, roundaboutExit: 0, maneuverDistM: 120, etaMin: 5, totalRemHm: 12,
    headingDeg: 90, hapticCode: 0, nextManeuverId: 1, zoneFlags: 0, streetUtf8: 'Nguyễn Huệ',
    stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: false, speedExceeded: false, wakeScreenNow: true, gpsWeak: false, speedLimitVerified: true },
    zones: { ecoHudMode: false }
  }, 1000);
  assert.equal(plat.keepOnCalls[plat.keepOnCalls.length - 1], true);

  // Next packet with wakeScreenNow=false restores keepScreenOn=false!
  bridge.state.handleDecodedFrame({
    msgType: 0x02, seq: 2, flags: 0x81, tripId: 10, tsDeltaMs: 1000, speedKphX10: 400, speedLimitKph: 50,
    camType: 0, camDistM: 0, maneuverId: 1, roundaboutExit: 0, maneuverDistM: 500, etaMin: 5, totalRemHm: 12,
    headingDeg: 90, hapticCode: 0, nextManeuverId: 1, zoneFlags: 0, streetUtf8: 'Nguyễn Huệ',
    stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: false, speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: true },
    zones: { ecoHudMode: false }
  }, 2000);
  assert.equal(plat.keepOnCalls[plat.keepOnCalls.length - 1], false);

  // DIM_SLEEP dims brightness and stop() restores normal brightness & keepScreenOn=false
  bridge.state.cyclePowerMode(); // ALWAYS_ON
  bridge.state.cyclePowerMode(); // AUTO_ECO
  bridge.state.cyclePowerMode(); // DIM_SLEEP
  assert.equal(plat.brightVals[plat.brightVals.length - 1], 40);
  bridge.stop();
  assert.equal(plat.keepOnCalls[plat.keepOnCalls.length - 1], false);
  assert.equal(plat.brightVals[plat.brightVals.length - 1], 180);
});

test('vela_bridge replays full mock_phone.py trip and drops corrupt frames cleanly', function () {
  var plat = makeMockPlatform();
  var bridge = velaBridge.createVelaBridge({ target: 'CAPSULE', platform: plat });
  bridge.start();
  plat.conn.onmessage({ data: 'deadbeef00' });
  assert.equal(bridge.getStats().droppedFrames, 1);

  var out = cp.execFileSync('python', [MOCK_PHONE, '--mode', 'trip', '--encoding', 'RAW_BINARY', '--format', 'jsonl'], {
    cwd: REPO_ROOT, encoding: 'utf8'
  });
  var ts = 10000;
  out.trim().split(/\r?\n/).forEach(function (l) {
    ts += 1000;
    plat.conn.onmessage({ data: JSON.parse(l).data }, ts);
  });
  var vm = bridge.getViewModel();
  assert.equal(vm.phase, 'NAVIGATING');
  assert.equal(vm.streetText, '189/11 Hoàng Cầm, Thủ Đức');
  assert.equal(vm.callAlert.visible, true);
  assert.equal(vm.mapImageReady, true);
  assert.equal(plat.fileWrites[0], 'internal://files/m0.png');
  bridge.stop();
});

test('R3 full-stack 4-hour soak (14,400 1Hz + 72,000 5Hz ticks via vela_bridge) + 8h Idle silence', function () {
  var plat = makeMockPlatform();
  var bridge = velaBridge.createVelaBridge({
    target: 'BANDPRO', platform: plat,
    timers: { setTimeout: function () { return 1; }, clearTimeout: function () {} }
  });
  bridge.start();
  var sentAfterBoot = plat.sent.length; // Only initial 0x01 caps

  // 8-hour Idle silence: 0 spurious TX packets
  for (var idleMin = 0; idleMin < 480; idleMin += 1) bridge.tick(1000 + idleMin * 60000);
  assert.equal(plat.sent.length, sentAfterBoot);
  assert.equal(bridge.getViewModel().phase, 'IDLE');

  // 4-hour soak: 14,400 1Hz telemetry frames * 5 ticks/sec = 72,000 5Hz ticks
  var baseTs = 30000000;
  for (var sec = 0; sec < 14400; sec += 1) {
    var now = baseTs + sec * 1000;
    var dist = sec < 14000 ? 1200 : Math.max(10, (14400 - sec) * 2);
    var eco = dist > 800;
    bridge.state.handleDecodedFrame({
      msgType: 0x02, seq: sec & 0xFF, flags: 0x81, tripId: 777, tsDeltaMs: 1000,
      speedKphX10: 500, speedLimitKph: 60, camType: 0, camDistM: 0,
      maneuverId: 1, roundaboutExit: 0, maneuverDistM: dist, etaMin: Math.max(1, Math.floor((14400 - sec) / 60)),
      totalRemHm: Math.max(1, 1440 - Math.floor(sec / 10)), headingDeg: 90, hapticCode: 0, nextManeuverId: 3,
      zoneFlags: eco ? 0x40 : 0, streetUtf8: 'QL1A Km ' + (sec % 200),
      stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: false, speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: true },
      zones: { ecoHudMode: eco }
    }, now);
    for (var sub = 1; sub <= 5; sub += 1) bridge.tick(now + sub * 200);
  }
  var finalVm = bridge.getViewModel();
  assert.equal(finalVm.phase, 'NAVIGATING');
  assert.ok(finalVm.steps.length <= 6);
  assert.equal(finalVm.watchStyle, 'ARROW_MINIMAL');
  assert.equal(plat.sent.length, sentAfterBoot + 1); // Exactly 1 MapRenderError, 0 spam
  bridge.stop();
});

test('source files obey Vela Safe-Boot and zero forbidden Watch-only API tokens', function () {
  var files = [];
  function walk(dir) {
    if (!fs.existsSync(dir)) return;
    fs.readdirSync(dir, { withFileTypes: true }).forEach(function (ent) {
      var full = path.join(dir, ent.name);
      if (ent.isDirectory()) walk(full);
      else if (/\.(js|ux)$/.test(ent.name)) files.push(full);
    });
  }
  walk(path.join(__dirname, '..', 'shared'));
  walk(path.join(__dirname, '..', 'src'));
  assert.ok(files.length >= 6);
  files.forEach(function (fp) {
    var content = fs.readFileSync(fp, 'utf8');
    assert.equal(/@system\.bluetooth\.ble/.test(content), false, fp + ' forbids BLE API');
    assert.equal(/vibrator\.start\s*\(/.test(content), false, fp + ' forbids vibrator.start');
  });
});
