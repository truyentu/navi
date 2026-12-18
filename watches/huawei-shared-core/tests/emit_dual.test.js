'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');
var cp = require('node:child_process');

var CORE_ROOT = path.resolve(__dirname, '..');
var EMIT_SCRIPT = path.join(CORE_ROOT, 'scripts', 'emit-dual.mjs');
var GEN_DIR = path.resolve(CORE_ROOT, '..', 'huawei-lite-js', 'shared', 'generated');

test('emit-dual.mjs emits all ES5.1 modules, passes acorn --ecma5, <48KB, <=300L, 0 SDK/ES6', function () {
  var raw = cp.execFileSync(process.execPath, [EMIT_SCRIPT], { cwd: CORE_ROOT, encoding: 'utf8' });
  var report = JSON.parse(raw);
  assert.equal(report.ok, true);
  assert.equal(report.verifiedCount, 8);

  var names = report.files.map(function (f) { return f.file; }).sort();
  assert.deepEqual(names, ['countdown.js', 'fsm.js', 'fsm_helpers.js', 'haptic.js', 'lunar.js', 'safe_area.js', 'uwp.js', 'uwp_wire.js']);
  report.files.forEach(function (entry) {
    assert.equal(entry.ecma5, 'PASS');
    assert.ok(entry.bytes > 0 && entry.bytes < 49152, entry.file + ' must be < 48KB');
    assert.ok(entry.lines <= 300, entry.file + ' must be <= 300L');
    var code = fs.readFileSync(path.join(GEN_DIR, entry.file), 'utf8');
    assert.equal(/\b(?:let|const|class|async|await)\b|=>|`/.test(code), false, entry.file + ' must be strict ES5');
  });
});

test('emitted ES5.1 fsm runs 60-min Lite Vector soak (3,600 1Hz ticks) + 8h Idle with 0 spam', function () {
  var fsm = require(path.join(GEN_DIR, 'fsm.js'));
  var emitted = [];
  var st = fsm.createWatchFsm({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    onWatchEventBase64: function (b64) { emitted.push(b64); }
  });

  // 8-hour Idle silence: 0 TX
  for (var m = 0; m < 480; m += 1) st.tick(1000 + m * 60000);
  assert.equal(emitted.length, 0);

  // 60-min active navigation at 1 Hz (3,600 frames) with 0x03 45-pt vector frames
  var pts = [];
  for (var p = 0; p < 45; p += 1) pts.push([-90 + p * 4, 90 - p * 4]);
  var base = 30000000;
  for (var sec = 0; sec < 3600; sec += 1) {
    var ts = base + sec * 1000;
    st.handleFrame({
      msgType: 0x02, seq: sec & 0xFF, flags: 0x81, tripId: 300, tsDeltaMs: 1000,
      speedKphX10: 400, speedLimitKph: 50, camType: 0, camDistM: 0,
      maneuverId: 1, roundaboutExit: 0, maneuverDistM: 350, etaMin: 60 - Math.floor(sec / 60),
      totalRemHm: 400 - Math.floor(sec / 10), headingDeg: 90, hapticCode: 0, nextManeuverId: 3,
      zoneFlags: 0, streetUtf8: 'Xa lộ Hà Nội ' + (sec % 100),
      stateFlags: { navActive: true, offRoute: false, inTunnel: false, arrived: false, speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: true },
      zones: { residentialZone: false, noLeftTurn: false, noRightTurn: false, noOvertaking: false, oddEvenParkingBan: false, peakHourBan: false, ecoHudMode: false }
    }, ts);
    st.handleFrame({
      msgType: 0x03, seq: sec & 0xFF, flags: 1, headingUpHint: true, scaleCmPerUnit: 150,
      originDxM: 0, originDyM: 0, routePts: pts, sideSegs: [[-20, 0, 20, 0]], pois: [[10, -10, 2]]
    }, ts + 100);
    st.tick(ts + 500);
  }
  var vm = st.getViewModel();
  assert.equal(vm.phase, 'NAVIGATING');
  assert.equal(vm.watchStyle, 'MAP_VISUAL');
  assert.equal(vm.vectorScene.route.length, 45);
  assert.ok(vm.steps.length <= 6);
  assert.equal(emitted.length, 0);
  st.destroy();
});
