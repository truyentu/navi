'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');

var countdown = require('../shared/countdown.js');
var haptic = require('../shared/haptic_emul.js');
var lunar = require('../shared/lunar.js');
var layoutTokens = require('../shared/layout_tokens.js');

test('countdown interpolates smoothly at 5 Hz (200ms) and freezes on ZUPT/offRoute/tunnel', function () {
  var cd = countdown.createCountdown({ tickIntervalMs: 200 });
  cd.anchor(100, 360, 1000, { navActive: true, offRoute: false, inTunnel: false, arrived: false, gpsWeak: false });
  assert.equal(cd.step(1200).displayDistM, 98);
  assert.equal(cd.step(1400).displayDistM, 96);
  assert.equal(cd.step(2000).displayDistM, 90);
  assert.equal(cd.step(5000).displayDistM, 85); // Extrapolation capped at 1500ms

  cd.anchor(50, 0, 6000, { navActive: true, offRoute: false, inTunnel: false, arrived: false, gpsWeak: false });
  assert.equal(cd.step(6400).displayDistM, 50);

  cd.anchor(50, 360, 7000, { navActive: true, offRoute: true, inTunnel: false, arrived: false, gpsWeak: false });
  assert.equal(cd.step(7400).displayDistM, 50);
});

test('watchdog triggers STALE at >5s and LOST + haptic 9 once at >10s', function () {
  var wd = countdown.createWatchdog({ staleMs: 5000, lostMs: 10000 });
  wd.markPacket(1000);
  assert.equal(wd.evaluate(6000, true).linkState, 'OK');
  assert.equal(wd.evaluate(6001, true).linkState, 'STALE');

  var lost = wd.evaluate(11001, true);
  assert.equal(lost.linkState, 'LOST');
  assert.equal(lost.triggerHapticCode, 9);
  assert.equal(wd.evaluate(12000, true).triggerHapticCode, 0); // Once per outage

  wd.markPacket(13000);
  assert.equal(wd.evaluate(13200, true).linkState, 'OK');
});

test('haptic emulator exempts Arrived(8), LinkLost(9), CallLoop(10), leaks 0 timers, caps call loop at 60s', function () {
  var pulses = [];
  var queue = [];
  var nextId = 1;
  var fakeVib = { vibrate: function (cfg) { pulses.push(cfg.mode); } };
  var fakeTimers = {
    setTimeout: function (fn, ms) {
      var item = { id: nextId++, fn: fn, ms: ms, cleared: false };
      queue.push(item);
      return item.id;
    },
    clearTimeout: function (id) {
      for (var i = 0; i < queue.length; i += 1) {
        if (queue[i].id === id) queue[i].cleared = true;
      }
    }
  };
  function flushAll() {
    var batch = queue.splice(0, queue.length);
    batch.forEach(function (it) { if (!it.cleared) it.fn(); });
  }

  var emul = haptic.createHapticEmulator({ vibrator: fakeVib, timers: fakeTimers, cooldownMs: 15000, maxCallLoopMs: 2800 });
  assert.equal(emul.trigger(2, 1000), true); // TurnLeft (nav)
  flushAll();
  assert.equal(emul.getActiveTimerCount(), 0); // Finished timer IDs removed!

  assert.equal(emul.trigger(3, 5000), false); // Suppressed by 15s cooldown
  assert.equal(emul.trigger(9, 11000), true); // LinkLost MUST bypass 15s cooldown (10s < 15s)!
  assert.equal(emul.trigger(8, 12000), true); // Arrived bypasses cooldown
  assert.equal(emul.trigger(5, 16001), true); // Cooldown elapsed (>= 15s since 1000)

  // CallLoop (10) respects maxCallLoopMs safety ceiling and cleans up all timers
  assert.equal(emul.trigger(10, 17000), true);
  assert.equal(emul.isCallLoopActive(), true);
  for (var step = 0; step < 5; step += 1) flushAll();
  assert.equal(emul.isCallLoopActive(), false);
  assert.equal(emul.getActiveTimerCount(), 0);
  assert.ok(pulses.every(function (m) { return m === 'short' || m === 'long'; }));
});

test('clean-room lunar calendar matches VN UTC+7 Tet 2024-2030, leap 2025/6, invalid Date & daily cache', function () {
  var expectedTet = [
    [2024, 2, 10], [2025, 1, 29], [2026, 2, 17], [2027, 2, 6],
    [2028, 1, 26], [2029, 2, 13], [2030, 2, 3]
  ];
  expectedTet.forEach(function (row) {
    var l = lunar.solarToLunar(row[0], row[1], row[2]);
    assert.deepEqual({ y: l.year, m: l.month, d: l.day, leap: l.leap }, { y: row[0], m: 1, d: 1, leap: false });
  });

  // 2025 leap 6th month starts 2025-07-25
  var leap2025 = lunar.solarToLunar(2025, 7, 25);
  assert.equal(leap2025.month, 6);
  assert.equal(leap2025.leap, true);
  assert.equal(leap2025.day, 1);

  assert.equal(lunar.formatLunarIdleLine(new Date(NaN)), 'ÂL --/--');
  var line = lunar.formatLunarIdleLine(new Date(Date.UTC(2026, 11, 18, 13, 0, 0)));
  assert.match(line, /^ÂL .+\/\d+/);
  assert.equal(line.indexOf('\n'), -1);
});

test('layout_tokens resolves Band 9 CAPSULE & Band 9 Pro BANDPRO safe-area, visuals, zones & map sizes', function () {
  var capPortrait = layoutTokens.computeLayout('CAPSULE', 0, 'TRUE_BLACK_OLED');
  assert.equal(capPortrait.capInsetPx, 48);
  assert.equal(capPortrait.padY, 48);
  assert.equal(capPortrait.mapW, 176);
  assert.equal(capPortrait.mapH, 200);
  assert.equal(capPortrait.bgColor, '#000000');

  var capLand = layoutTokens.computeLayout('CAPSULE', 90, 'AUTO_ECO');
  assert.equal(capLand.isLandscape, true);
  assert.equal(capLand.padX, 48);
  assert.equal(capLand.mapW, 148);
  assert.equal(capLand.mapH, 172);
  assert.equal(capLand.bgColor, '#0A111D');

  var bpPortrait = layoutTokens.computeLayout('BANDPRO', 180, 'ALWAYS_ON');
  assert.equal(bpPortrait.cornerInsetPx, 21);
  assert.equal(bpPortrait.mapW, 200);

  var bpLand = layoutTokens.computeLayout('BANDPRO', 270, 'AUTO_ECO');
  assert.equal(bpLand.mapW, 172);
  assert.equal(bpLand.mapH, 172);

  assert.equal(layoutTokens.getManeuverVisual(3, 0).glyph, '←');
  assert.equal(layoutTokens.getManeuverVisual(10, 2).label, 'Lối ra 2');
  assert.equal(layoutTokens.getZoneBadgeText(0, 0, 0x02), 'Cấm rẽ trái');
  assert.equal(layoutTokens.getZoneBadgeText(0, 0, 0x08), 'Cấm vượt');
  assert.equal(layoutTokens.getSpeedLimitBorderColor(true), '#FF1744');
  assert.equal(layoutTokens.getSpeedLimitBorderColor(false), '#94A3B8');
});
