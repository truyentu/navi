'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var path = require('node:path');
var cp = require('node:child_process');

var GEN_DIR = path.resolve(__dirname, '..', '..', 'huawei-lite-js', 'shared', 'generated');
var uwp = require(path.join(GEN_DIR, 'uwp.js'));
var fsm = require(path.join(GEN_DIR, 'fsm.js'));

var REPO_ROOT = path.resolve(__dirname, '..', '..', '..');
var MOCK_PHONE = path.join(REPO_ROOT, 'sim-mock', 'navi-mock-phone', 'mock_phone.py');

function makeNavFrame(overrides) {
  var base = {
    msgType: 0x02, seq: 1, flags: 0x81, tripId: 1024, tsDeltaMs: 1000,
    speedKphX10: 360, speedLimitKph: 50, camType: 0, camDistM: 0,
    maneuverId: 3, roundaboutExit: 0, maneuverDistM: 200, etaMin: 12,
    totalRemHm: 45, headingDeg: 90, hapticCode: 0, nextManeuverId: 6,
    zoneFlags: 0, streetUtf8: 'Hoàng Cầm, Thủ Đức',
    stateFlags: {
      navActive: true, offRoute: false, inTunnel: false, arrived: false,
      speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: true
    },
    zones: {
      residentialZone: false, noLeftTurn: false, noRightTurn: false,
      noOvertaking: false, oddEvenParkingBan: false, peakHourBan: false, ecoHudMode: false
    }
  };
  if (overrides) { Object.keys(overrides).forEach(function (k) { base[k] = overrides[k]; }); }
  return base;
}

test('cold boot starts IDLE (<50ms), Watch Fit 5 layout & clean lunar line', function () {
  var t0 = Date.now();
  var st = fsm.createWatchFsm({ archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68, nowMs: Date.UTC(2026, 11, 18, 13, 0, 0) });
  assert.ok(Date.now() - t0 < 50);
  var vm = st.getViewModel();
  assert.equal(vm.phase, 'IDLE');
  assert.equal(vm.layout.padX, 26);
  assert.equal(vm.screenPolicy.keepScreenOn, false);
  assert.equal(vm.lunarLine, 'ÂL Mùng 10/11');
});

test('replays mock_phone.py BASE64_WRAP trip, projects <=45 vector pts, ignores 0x04, handles corrupt b64', function () {
  var emitted = [];
  var st = fsm.createWatchFsm({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    onWatchEventBase64: function (b64) { emitted.push(uwp.decodeBase64Frame(b64, 1024)); }
  });
  assert.equal(st.handleBase64Message('!!!bad!!!', 1000).ok, false);

  var out = cp.execFileSync('python', [MOCK_PHONE, '--mode', 'trip', '--encoding', 'BASE64_WRAP', '--format', 'jsonl'], {
    cwd: REPO_ROOT, encoding: 'utf8'
  });
  var ts = 10000;
  out.trim().split(/\r?\n/).forEach(function (line) {
    ts += 1000;
    assert.equal(st.handleBase64Message(JSON.parse(line).data, ts).ok, true);
  });
  var vm = st.getViewModel();
  assert.equal(vm.phase, 'NAVIGATING');
  assert.equal(vm.vectorScene.route.length, 45);
  assert.equal(vm.callAlert.visible, true);
  assert.equal(emitted.some(function (e) { return e.eventType === 6; }), false);
});

test('clock rollback does NOT blind Watchdog 5s/10s, countdown, or Anti-Black-Screen >5s', function () {
  var emitted = [], pulses = [];
  var st = fsm.createWatchFsm({
    archetype: 'ROUND', screenW: 466, screenH: 466, cornerRadiusPx: 233,
    vibrateFn: function (m) { pulses.push(m); },
    timers: { setTimeout: function () { return 1; }, clearTimeout: function () {} },
    onWatchEventBase64: function (b64) { emitted.push(uwp.decodeBase64Frame(b64, 1024)); }
  });
  st.handleFrame(makeNavFrame({ maneuverDistM: 100, speedKphX10: 360, hapticCode: 2 }), 60000);
  st.tick(61000); // 90 m
  assert.equal(st.getViewModel().displayDistM, 90);

  // RTOS clock rolls back 50s to t=10000 -> displayDistM must NOT jump back to 100 m!
  st.tick(10000);
  assert.equal(st.getViewModel().displayDistM, 90);
  // 5.001s after rollback -> STALE + Anti-Black-Screen triggers cleanly!
  st.tick(15001);
  assert.equal(st.getViewModel().linkState, 'STALE');
  assert.equal(st.getViewModel().watchStyle, 'ARROW_MINIMAL');
  assert.equal(emitted.some(function (e) { return e.eventType === 19; }), true);
  // 10.001s after rollback -> LOST + LinkLost haptic 9 fires bypassing 15s cooldown!
  var beforeLost = pulses.length;
  st.tick(20001);
  assert.equal(st.getViewModel().linkState, 'LOST');
  assert.ok(pulses.length > beforeLost);
});

test('wakeScreenNow overrides DIM_SLEEP/TRUE_BLACK_OLED and restores cleanly; enterIdle clears stale nav data', function () {
  var policies = [];
  var st = fsm.createWatchFsm({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    onScreenPolicyChange: function (p) { policies.push(p); }
  });
  st.cyclePowerMode(); // DIM_SLEEP
  st.handleFrame(makeNavFrame({
    stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: false, speedExceeded: true, wakeScreenNow: true, gpsWeak: false, speedLimitVerified: true }
  }), 1000);
  assert.equal(st.getViewModel().screenPolicy.keepScreenOn, true);
  assert.equal(st.getViewModel().screenPolicy.dimmed, false);

  st.handleFrame(makeNavFrame({
    stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: false, speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: true }
  }), 2000);
  assert.equal(st.getViewModel().screenPolicy.keepScreenOn, false);
  assert.equal(st.getViewModel().screenPolicy.dimmed, true);

  st.stopNav();
  var idleVm = st.getViewModel();
  assert.equal(idleVm.phase, 'IDLE');
  assert.equal(idleVm.steps.length, 0);
  assert.equal(idleVm.streetText, '');
  assert.equal(idleVm.screenPolicy.keepScreenOn, false);
});

test('CallAlert matches callId on callEnded, suppresses re-ring on mutedCallId, plus ARRIVED & reportSpeedCam', function () {
  var emitted = [], pulses = [];
  var st = fsm.createWatchFsm({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    vibrateFn: function (m) { pulses.push(m); },
    timers: { setTimeout: function () { return 1; }, clearTimeout: function () {} },
    onWatchEventBase64: function (b64) { emitted.push(uwp.decodeBase64Frame(b64, 1024)); }
  });
  st.handleFrame(makeNavFrame({ tripId: 55 }), 1000);
  st.reportSpeedCam();
  st.handleFrame({
    msgType: 0x06, seq: 3, flags: 0x01, callId: 99, appId: 1, callerUtf8: 'Anh Minh',
    callFlags: { ringingLoop: true, callEndedOrAnswered: false, isVideoCall: false }
  }, 1500);
  st.muteCallAlert();
  var countAfterMute = pulses.length;

  // Re-sent ringingLoop for muted callId 99 must NOT re-ring
  st.handleFrame({
    msgType: 0x06, seq: 4, flags: 0x01, callId: 99, appId: 1, callerUtf8: 'Anh Minh',
    callFlags: { ringingLoop: true, callEndedOrAnswered: false, isVideoCall: false }
  }, 1800);
  assert.equal(pulses.length, countAfterMute);

  // Stale callEnded for callId 88 must NOT dismiss active callId 99
  st.handleFrame({
    msgType: 0x06, seq: 5, flags: 0x02, callId: 88, appId: 1, callerUtf8: 'Old',
    callFlags: { ringingLoop: false, callEndedOrAnswered: true, isVideoCall: false }
  }, 2000);
  assert.equal(st.getViewModel().callAlert.visible, true);

  // Matching callEnded for callId 99 clears banner
  st.handleFrame({
    msgType: 0x06, seq: 6, flags: 0x02, callId: 99, appId: 1, callerUtf8: 'Anh Minh',
    callFlags: { ringingLoop: false, callEndedOrAnswered: true, isVideoCall: false }
  }, 2200);
  assert.equal(st.getViewModel().callAlert.visible, false);

  // ARRIVED state
  st.handleFrame(makeNavFrame({
    tripId: 55, stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: true, speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: true }
  }), 3000);
  assert.equal(st.getViewModel().phase, 'ARRIVED');
  assert.equal(emitted.some(function (e) { return e.eventType === 1 && e.tripId === 55; }), true);
  assert.equal(emitted.some(function (e) { return e.eventType === 17 && e.param1 === 99; }), true);
});

test('eco-freeze >800m suppresses drought, plus 4 styles/rotations, Rain Lock, Detach/Resync & CallAlert survive enterIdle', function () {
  var emitted = [];
  var st = fsm.createWatchFsm({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    onWatchEventBase64: function (b64) { emitted.push(uwp.decodeBase64Frame(b64, 1024)); }
  });
  st.handleFrame(makeNavFrame({ tripId: 77, maneuverDistM: 1200 }), 1000);
  assert.equal(st.getViewModel().autoEcoPill, true);
  st.tick(9000); // > 5s without 0x03 vector, but eco-frozen -> 0 drought fallback!
  assert.equal(st.getViewModel().watchStyle, 'MAP_VISUAL');
  assert.equal(emitted.some(function (e) { return e.eventType === 19; }), false);

  // Cycle 4 styles and 4 rotations back to initial
  var styles = [st.getViewModel().watchStyle];
  var rots = [st.getViewModel().rotationDeg];
  for (var i = 0; i < 4; i += 1) {
    st.cycleWatchStyle(10000 + i * 100);
    st.rotateNext();
    styles.push(st.getViewModel().watchStyle);
    rots.push(st.getViewModel().rotationDeg);
  }
  assert.deepEqual(styles, ['MAP_VISUAL', 'ARROW_MINIMAL', 'LANE_HUD_3D', 'RADAR_SPLIT_SPORT', 'MAP_VISUAL']);
  assert.deepEqual(rots, [0, 90, 180, 270, 0]);

  // Rain Lock hides bottom bar & blocks step list
  st.toggleStepList();
  assert.equal(st.getViewModel().stepListVisible, true);
  st.setRainLock(true);
  assert.equal(st.getViewModel().showBottomBar, false);
  assert.equal(st.getViewModel().stepListVisible, false);
  st.toggleStepList();
  assert.equal(st.getViewModel().stepListVisible, false);

  // Detach (9), Resync (10), and active CallAlert surviving enterIdle
  st.detachWatch();
  assert.equal(st.getViewModel().watchDetached, true);
  st.resyncTrip();
  assert.equal(st.getViewModel().watchDetached, false);
  st.handleFrame({
    msgType: 0x06, seq: 9, flags: 0x01, callId: 12, appId: 2, callerUtf8: 'Lan',
    callFlags: { ringingLoop: false, callEndedOrAnswered: false, isVideoCall: true }
  }, 11000);
  st.enterIdle();
  assert.equal(st.getViewModel().phase, 'IDLE');
  assert.equal(st.getViewModel().callAlert.visible, true);
  assert.equal(emitted.some(function (e) { return e.eventType === 9; }), true);
  assert.equal(emitted.some(function (e) { return e.eventType === 10; }), true);
  assert.equal(emitted.filter(function (e) { return e.eventType === 18; }).length, 4);
});
