'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var path = require('node:path');

var GEN_DIR = path.resolve(__dirname, '..', '..', 'huawei-lite-js', 'shared', 'generated');
var safeArea = require(path.join(GEN_DIR, 'safe_area.js'));
var haptic = require(path.join(GEN_DIR, 'haptic.js'));
var lunar = require(path.join(GEN_DIR, 'lunar.js'));

test('safe_area computes Watch Fit 5 (408x480) cornerInset, landscape scale, and Round 466 inscribed box', function () {
  assert.equal(safeArea.computeRectCornerInset(68), 26);
  var fitPort = safeArea.computeSafeLayout('RECT', 408, 480, 68, 0, 'AUTO_ECO');
  assert.equal(fitPort.padX, 26);
  assert.equal(fitPort.padY, 26);
  assert.equal(fitPort.bgColor, '#000000');

  var fitLand = safeArea.computeSafeLayout('RECT', 408, 480, 68, 90, 'ALWAYS_ON');
  assert.equal(fitLand.isLandscape, true);
  assert.deepEqual(fitLand.splitPct, [72, 28]);
  assert.equal(fitLand.distancePx, 64); // Uses min(w,h)/wRef so landscape font does not overflow 28% col

  assert.equal(safeArea.computeRoundChordWidth(466, 233, 16), 434);
  assert.equal(safeArea.computeRoundChordWidth(466, 0, 16), 0);
  var roundLay = safeArea.computeSafeLayout('ROUND', 466, 466, 233, 0, 'TRUE_BLACK_OLED');
  // Inscribed square corners must lie strictly inside R=233 circular bezel
  var bx = roundLay.canvasBox;
  var dx = Math.abs(bx.x - 233), dy = Math.abs(bx.y - 233);
  assert.ok(Math.sqrt(dx * dx + dy * dy) <= 233, 'Round canvas corner must stay inside bezel');
});

test('safe_area projects 0x03 Int8 vector isotropically into canvas clamped to <= 45 points', function () {
  var pts = [];
  for (var i = 0; i < 60; i += 1) pts.push([-100 + i * 3, 100 - i * 3]);
  var projected = safeArea.projectVectorFrameToCanvas({
    routePts: pts, sideSegs: [[-40, 0, 40, 0]], pois: [[10, -20, 2]]
  }, { x: 26, y: 80, w: 356, h: 240 }, 45);
  assert.equal(projected.route.length, 45);
  projected.route.forEach(function (pt) {
    assert.ok(pt.x >= 26 && pt.x <= 382 && pt.y >= 80 && pt.y <= 320);
  });
});

test('haptic enforces 15s cooldown, exempts 8/9/10, handles clock rollback & NaN, leaks 0 timers', function () {
  var pulses = [], queue = [], nextId = 1;
  var timers = {
    setTimeout: function (fn, ms) { var item = { id: nextId++, fn: fn, ms: ms, cleared: false }; queue.push(item); return item.id; },
    clearTimeout: function (id) { queue.forEach(function (q) { if (q.id === id) q.cleared = true; }); }
  };
  function flush() { queue.splice(0, queue.length).forEach(function (q) { if (!q.cleared) q.fn(); }); }

  var h = haptic.createHapticScheduler({
    vibrateFn: function (mode) { pulses.push(mode); },
    timers: timers, cooldownMs: 15000, maxCallLoopMs: 2800
  });
  assert.equal(h.trigger(2, 50000), true);
  flush();
  assert.equal(h.getActiveTimerCount(), 0);
  assert.equal(h.trigger(3, NaN), false); // NaN must not poison cooldown
  assert.equal(h.trigger(3, 55000), false); // Still within 15s cooldown
  assert.equal(h.trigger(3, 10000), true); // Clock rollback re-baselines safely
  assert.equal(h.trigger(9, 11000), true); // LinkLost exempt
  assert.equal(h.trigger(8, 12000), true); // Arrived exempt

  assert.equal(h.trigger(10, 17000), true);
  for (var step = 0; step < 5; step += 1) flush();
  assert.equal(h.isCallLoopActive(), false);
  assert.equal(h.getActiveTimerCount(), 0);
});

test('lunar clean-room UTC+7 calendar matches 2024-2035 Tet, leap months, New Year Eve & bounds', function () {
  var tets = [
    [2024, 2, 10], [2025, 1, 29], [2026, 2, 17], [2027, 2, 6],
    [2028, 1, 26], [2029, 2, 13], [2030, 2, 3], [2031, 1, 23],
    [2032, 2, 11], [2033, 1, 31], [2034, 2, 19], [2035, 2, 8]
  ];
  tets.forEach(function (row) {
    assert.deepEqual(lunar.solarToLunar(row[0], row[1], row[2]), { day: 1, month: 1, year: row[0], leap: false });
  });
  assert.deepEqual(lunar.solarToLunar(2025, 1, 28), { day: 29, month: 12, year: 2024, leap: false });
  assert.deepEqual(lunar.solarToLunar(2025, 7, 25), { day: 1, month: 6, year: 2025, leap: true });
  assert.equal(lunar.solarToLunar(2036, 1, 28), null); // Out of 2024-2035 table range
  assert.equal(lunar.formatLunarIdleLine(NaN), 'ÂL --/--');
  assert.equal(lunar.formatLunarIdleLine(Infinity), 'ÂL --/--');
  assert.equal(lunar.formatLunarIdleLine(Date.UTC(2026, 11, 18, 13, 0, 0)), 'ÂL Mùng 10/11');
});
