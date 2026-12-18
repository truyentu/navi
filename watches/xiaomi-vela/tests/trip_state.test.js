'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');

var tripState = require('../shared/trip_state.js');
var decoder = require('../shared/uwp_decoder.js');

var PNG_BYTES = Uint8Array.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4, 5, 6, 7, 8]);

function makeNavFrame(overrides) {
  return Object.assign({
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
  }, overrides || {});
}

test('cold boot starts Idle in <50ms with zero PNG work and 1-line lunar text', function () {
  var t0 = Date.now();
  var st = tripState.createTripState({ target: 'CAPSULE', nowMs: 1000 });
  assert.ok(Date.now() - t0 < 50);
  var vm = st.getViewModel();
  assert.equal(vm.phase, 'IDLE');
  assert.equal(vm.mapImageReady, false);
  assert.equal(vm.mapImageUri, '');
  assert.ok(vm.lunarLine.length > 0 && vm.lunarLine.indexOf('\n') === -1);
});

test('handles 4 styles, 4 rotations, 4 power modes, Auto Eco pill, and Rain Lock', function () {
  var emitted = [];
  var st = tripState.createTripState({
    target: 'BANDPRO',
    onWatchEvent: function (bytes) { emitted.push(decoder.decodeUwpFrame(bytes)); }
  });

  st.handleDecodedFrame(makeNavFrame({ maneuverDistM: 1200, zoneFlags: 0x40, zones: { ecoHudMode: true } }), 1000);
  var vm = st.getViewModel();
  assert.equal(vm.phase, 'NAVIGATING');
  assert.equal(vm.autoEcoPill, true);
  assert.equal(vm.powerLabel, 'ECO');
  assert.equal(vm.showBottomBar, true);

  var styles = [vm.watchStyle];
  for (var i = 0; i < 4; i += 1) {
    st.cycleWatchStyle(1500 + i * 100);
    styles.push(st.getViewModel().watchStyle);
  }
  assert.deepEqual(styles.slice(0, 4), ['MAP_VISUAL', 'ARROW_MINIMAL', 'LANE_HUD_3D', 'RADAR_SPLIT_SPORT']);
  assert.equal(styles[4], 'MAP_VISUAL');
  assert.equal(emitted[0].eventType, 18);

  var rots = [st.getViewModel().rotationDeg];
  for (var r = 0; r < 4; r += 1) { st.rotateNext(); rots.push(st.getViewModel().rotationDeg); }
  assert.deepEqual(rots, [0, 90, 180, 270, 0]);

  var pmodes = [st.getViewModel().powerMode];
  for (var p = 0; p < 4; p += 1) { st.cyclePowerMode(); pmodes.push(st.getViewModel().powerMode); }
  assert.equal(new Set(pmodes.slice(0, 4)).size, 4);

  st.toggleStepList();
  assert.equal(st.getViewModel().stepListVisible, true);
  st.setRainLock(true);
  assert.equal(st.getViewModel().rainLock, true);
  assert.equal(st.getViewModel().showBottomBar, false);
  assert.equal(st.getViewModel().stepListVisible, false);
});

test('0x06 CallAlert shows 38% banner, mutes with event 17, survives enterIdle, clears on callEnded', function () {
  var emitted = [];
  var st = tripState.createTripState({
    target: 'CAPSULE',
    onWatchEvent: function (bytes) { emitted.push(decoder.decodeUwpFrame(bytes)); }
  });
  st.handleDecodedFrame(makeNavFrame(), 1000);
  st.handleDecodedFrame({
    msgType: 0x06, seq: 3, flags: 0x01, callId: 77, appId: 1,
    callerUtf8: 'Trần Thị Thu Hà',
    callFlags: { ringingLoop: true, callEndedOrAnswered: false, isVideoCall: false }
  }, 1100);

  var vm = st.getViewModel();
  assert.equal(vm.callAlert.visible, true);
  assert.equal(vm.callAlert.appName, 'Zalo');
  assert.ok(vm.callAlert.bannerHeightPct >= 35 && vm.callAlert.bannerHeightPct <= 40);

  // Entering IDLE must NOT dismiss an active P0 CallAlert
  st.enterIdle();
  assert.equal(st.getViewModel().phase, 'IDLE');
  assert.equal(st.getViewModel().callAlert.visible, true);

  st.muteCallAlert();
  assert.equal(emitted.some(function (e) { return e.eventType === 17 && e.param1 === 77; }), true);

  st.handleDecodedFrame({
    msgType: 0x06, seq: 4, flags: 0x02, callId: 77, appId: 1,
    callerUtf8: 'Trần Thị Thu Hà',
    callFlags: { ringingLoop: false, callEndedOrAnswered: true, isVideoCall: false }
  }, 1500);
  assert.equal(st.getViewModel().callAlert.visible, false);
});

test('exiting Long-Straight Freeze does NOT false-trigger Anti-Black-Screen at 200ms', function () {
  var emitted = [];
  var st = tripState.createTripState({
    target: 'BANDPRO',
    onWatchEvent: function (bytes) { emitted.push(decoder.decodeUwpFrame(bytes)); }
  });
  // Receive bitmap at t=1000, then enter long straight >800m for 20s, then exit at t=22000
  st.handleDecodedFrame(makeNavFrame({ maneuverDistM: 200 }), 1000);
  st.handleDecodedFrame({
    msgType: 0x04, seq: 2, flags: 0, tripId: 1024, bitmapId: 1,
    chunkIdx: 0, chunkTotal: 1, width: 200, height: 200, fmt: 2, chunkData: PNG_BYTES
  }, 1100);
  st.handleDecodedFrame(makeNavFrame({ maneuverDistM: 1500, zoneFlags: 0x40, zones: { ecoHudMode: true } }), 2000);
  st.handleDecodedFrame(makeNavFrame({ maneuverDistM: 400, zoneFlags: 0, zones: { ecoHudMode: false } }), 22000);

  st.tick(22200); // 200ms after leaving eco freeze -> MUST NOT alarm!
  assert.equal(st.getViewModel().watchStyle, 'MAP_VISUAL');
  assert.equal(emitted.some(function (e) { return e.eventType === 19; }), false);

  // Only after > 5000ms without fresh bitmap does Anti-Black-Screen trigger
  st.tick(27200);
  assert.equal(st.getViewModel().watchStyle, 'ARROW_MINIMAL');
  assert.equal(emitted.some(function (e) { return e.eventType === 19; }), true);
});

test('Watchdog >10s fires LinkLost haptic 9 even right after a nav turn haptic (cooldown exempt)', function () {
  var vibModes = [];
  var st = tripState.createTripState({
    target: 'CAPSULE',
    vibrator: { vibrate: function (cfg) { vibModes.push(cfg.mode); } },
    timers: { setTimeout: function () { return 1; }, clearTimeout: function () {} }
  });
  st.handleDecodedFrame(makeNavFrame({ hapticCode: 2 }), 1000);
  var before = vibModes.length;
  st.tick(11001); // 10.001s silence (< 15s nav cooldown!)
  assert.equal(st.getViewModel().linkState, 'LOST');
  assert.ok(vibModes.length > before, 'LinkLost haptic 9 must fire despite recent nav haptic');
});

test('0x04 double-buffer drops frames in IDLE, emits event 6 on async swap, and Detach/Resync work', function () {
  var emitted = [];
  var st = tripState.createTripState({
    target: 'CAPSULE',
    onWatchEvent: function (bytes) { emitted.push(decoder.decodeUwpFrame(bytes)); }
  });
  // In IDLE, 0x04 must be dropped with 0 TX
  st.handleDecodedFrame({
    msgType: 0x04, seq: 1, flags: 0, tripId: 2048, bitmapId: 1,
    chunkIdx: 0, chunkTotal: 1, width: 176, height: 200, fmt: 2, chunkData: PNG_BYTES
  }, 900);
  assert.equal(emitted.length, 0);

  st.handleDecodedFrame(makeNavFrame({ tripId: 2048 }), 1000);
  st.handleDecodedFrame({
    msgType: 0x04, seq: 2, flags: 0, tripId: 2048, bitmapId: 5,
    chunkIdx: 0, chunkTotal: 1, width: 176, height: 200, fmt: 2, chunkData: PNG_BYTES
  }, 1200);
  assert.equal(st.getViewModel().mapImageReady, true);
  assert.equal(emitted.some(function (e) { return e.eventType === 6 && e.param1 === 5; }), true);

  st.detachWatch();
  assert.equal(emitted.some(function (e) { return e.eventType === 9 && e.tripId === 2048; }), true);
  st.resyncTrip();
  assert.equal(emitted.some(function (e) { return e.eventType === 10 && e.tripId === 2048; }), true);
});
