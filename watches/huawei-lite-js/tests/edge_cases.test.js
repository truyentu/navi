'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');

var navPageMod = require('../shared/pages/nav_page.js');
var bridgeMod = require('../shared/p2p_bridge.js');
var canvasMod = require('../shared/canvas_renderer.js');
var uiMod = require('../shared/ui_helpers.js');
var safeAreaMod = require('../shared/generated/safe_area.js');
var uwpMod = require('../shared/generated/uwp.js');
var h = require('./test_helpers.js');

var LITE_ROOT = path.resolve(__dirname, '..');

function makeTimers() {
  var id = 1;
  var tos = [];
  var ivs = [];
  return {
    setTimeout: function (fn, ms) { var t = { id: id, fn: fn, ms: ms, c: false }; id += 1; tos.push(t); return t.id; },
    clearTimeout: function (tid) { for (var i = 0; i < tos.length; i += 1) { if (tos[i].id === tid) tos[i].c = true; } },
    setInterval: function (fn, ms) { var t = { id: id, fn: fn, ms: ms, c: false }; id += 1; ivs.push(t); return t.id; },
    clearInterval: function (tid) { for (var i = 0; i < ivs.length; i += 1) { if (ivs[i].id === tid) ivs[i].c = true; } },
    fireTimeout: function (ms) {
      var snap = tos.length;
      for (var i = 0; i < snap; i += 1) {
        if (!tos[i].c && tos[i].ms === ms) { tos[i].c = true; tos[i].fn(); }
      }
    }
  };
}

function encodeNav02B64(seq, distM, flags) {
  var s = Buffer.from('Trần Hưng Đạo', 'utf8');
  var b = [0xA1, 0x02, seq & 0xFF, flags & 0xFF, 11, 0, 232, 3, 144, 1, 50, 0, 0, 0, 3, 0,
    distM & 0xFF, (distM >>> 8) & 0xFF, 0, 0, 8, 0, 20, 0, 90, 0, 0, 6, 0, s.length];
  for (var i = 0; i < s.length; i += 1) b.push(s[i]);
  b.push(uwpMod.crc8Ccitt(b, b.length));
  return uwpMod.encodeBase64Wrap(b, 1024);
}

test('unresponsive Huawei Health clears splash at 3000ms boot_timeout; onFailure clears splash immediately', function () {
  // Case 1: registerReceiver never calls onSuccess or onFailure -> 3000 ms timeout clears splash
  var t1 = makeTimers();
  var p1 = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68, timers: t1,
    platform: { p2pClient: { registerReceiver: function () {} } }
  });
  p1.onInit();
  p1.onReady();
  t1.fireTimeout(200);
  assert.equal(p1.bootSplashVisible, true);
  t1.fireTimeout(3000);
  assert.equal(p1.bootSplashVisible, false);
  assert.ok(p1.bootStatusText.indexOf('offline') >= 0);
  p1.onDestroy();

  // Case 2: registerReceiver invokes onFailure -> immediately exits splash with Vietnamese status
  var t2 = makeTimers();
  var p2 = navPageMod.createLiteNavPage({
    archetype: 'ROUND', screenW: 466, screenH: 466, cornerRadiusPx: 233, timers: t2,
    platform: { p2pClient: { registerReceiver: function (cb) { if (cb && cb.onFailure) cb.onFailure(); } } }
  });
  p2.onInit();
  p2.onReady();
  t2.fireTimeout(200);
  assert.equal(p2.bootSplashVisible, false);
  assert.ok(p2.bootStatusText.indexOf('Huawei Health') >= 0);
  p2.onDestroy();
});

test('onCanvasTap temporarily wakes TRUE_BLACK_OLED with 0 BLE TX and restores sleep after expiry', function () {
  var t = makeTimers();
  var now = 10000;
  var sent = [];
  var keepOn = [];
  var bright = [];
  var receiver = null;
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    timers: t, nowFn: function () { return now; },
    platform: {
      p2pClient: {
        registerReceiver: function (cb) { receiver = cb; if (cb && cb.onSuccess) cb.onSuccess(); },
        send: function (m, cb) { sent.push(m.data || m); if (cb && cb.onSendResult) cb.onSendResult({ code: 207 }); }
      },
      brightness: {
        setKeepScreenOn: function (c) { keepOn.push(Boolean(c.keepScreenOn)); },
        setValue: function (c) { bright.push(c.value); }
      }
    }
  });
  page.onInit();
  page.onReady();
  t.fireTimeout(200);
  receiver.onReceiveMessage({ data: encodeNav02B64(1, 200, 0x81) });

  // Switch to TRUE_BLACK_OLED -> keepScreenOn=false, brightness=5
  page.onCyclePowerMode(); // DIM_SLEEP
  page.onCyclePowerMode(); // TRUE_BLACK_OLED
  assert.equal(keepOn[keepOn.length - 1], false);
  assert.equal(bright[bright.length - 1], 5);

  var txBeforeTap = sent.length;
  page.onCanvasTap();
  assert.equal(sent.length, txBeforeTap); // Zero BLE TX on wake tap
  assert.equal(keepOn[keepOn.length - 1], true);
  assert.equal(bright[bright.length - 1], 180);

  // After 4500ms wake expires -> returns to TRUE_BLACK_OLED sleep
  now += 4500;
  page.runTick(now);
  assert.equal(keepOn[keepOn.length - 1], false);
  assert.equal(bright[bright.length - 1], 5);
  page.onDestroy();
});

test('late P2pClient send callback after bridge.stop() does not corrupt stats or throw', function () {
  var heldCb = null;
  var br = bridgeMod.createP2pBridge({
    archetype: 'ROUND', screenW: 466, screenH: 466, cornerRadiusPx: 233,
    platform: {
      p2pClient: {
        registerReceiver: function (cb) { if (cb && cb.onSuccess) cb.onSuccess(); },
        unregisterReceiver: function () {},
        send: function (_m, cb) { heldCb = cb; }
      }
    }
  });
  br.start();
  assert.ok(heldCb !== null);
  br.stop();
  heldCb.onSendResult({ code: 207 });
  assert.equal(br.getStats().txFrames, 0);
});

test('canvas_renderer rotates LANE_HUD_3D and RADAR_SPLIT_SPORT geometry across 0/90/180/270 deg', function () {
  var r = canvasMod.createVectorCanvasRenderer();
  var arcsAt0 = [];
  var arcsAt90 = [];
  function makeCtx(bucket) {
    return {
      fillStyle: '', strokeStyle: '', lineWidth: 1,
      fillRect: function () {}, beginPath: function () {}, moveTo: function () {},
      lineTo: function () {}, closePath: function () {}, stroke: function () {}, fill: function () {},
      arc: function (x, y, rad) { if (rad === 8) bucket.push({ x: x, y: y }); }
    };
  }
  var baseVm = {
    phase: 'NAVIGATING', watchStyle: 'RADAR_SPLIT_SPORT', rotationDeg: 0,
    autoEcoPill: false, accentColor: '#00E5FF', maneuverId: 3, camType: 2,
    hasVectorScene: false, vectorScene: { route: [], sideSegs: [], pois: [] },
    layout: { canvasBox: { x: 0, y: 0, w: 300, h: 300 } }
  };
  r.render(makeCtx(arcsAt0), baseVm, 1000, true);
  baseVm.rotationDeg = 90;
  r.render(makeCtx(arcsAt90), baseVm, 2000, true);
  assert.equal(arcsAt0.length, 1);
  assert.equal(arcsAt90.length, 1);
  // At 0 deg blip is at top (x=150, y<150); at 90 deg CW blip rotates to right (x>150, y=150)
  assert.equal(arcsAt0[0].x, 150);
  assert.ok(arcsAt0[0].y < 150);
  assert.ok(arcsAt90[0].x > 150);
  assert.equal(arcsAt90[0].y, 150);
});

test('BLOCKER 4 & MAJOR 8: HML/CSS class parity, 4-rotation synced layout, vertical landscape HUD, step-list & round chords', function () {
  var dirs = [
    path.join(LITE_ROOT, 'targets', 'entry-rect', 'src', 'main', 'js', 'default', 'pages', 'index'),
    path.join(LITE_ROOT, 'targets', 'entry-round', 'src', 'main', 'js', 'default', 'pages', 'index')
  ];
  var dynClasses = [
    'nav-port', 'nav-land', 'col-full', 'col-map-land', 'col-hud-land', 'arrow-lg', 'arrow-md',
    'speed-row', 'speed-col-land', 'radar-box', 'radar-box-land', 'speed-val', 'speed-val-land',
    'limit-badge', 'limit-badge-land', 'limit-txt', 'limit-txt-land', 'eta-val', 'eta-val-land'
  ];
  var mixedClassRe = new RegExp('class="[^"]*\\s+\\{\\{');
  var inlineClockRe = new RegExp('class="idle-clock"\\s+style="');
  var staticClassRe = new RegExp('class="([a-z0-9-]+)"', 'g');
  dirs.forEach(function (dir) {
    var hml = fs.readFileSync(path.join(dir, 'index.hml'), 'utf8');
    var css = fs.readFileSync(path.join(dir, 'index.css'), 'utf8');
    assert.equal(hml.indexOf('rotClass'), -1, 'dead rotClass must be removed');
    assert.equal(mixedClassRe.test(hml), false, 'must not mix static and dynamic class');
    assert.equal(inlineClockRe.test(hml), false, 'Splash & Idle clock font-size must match');
    assert.ok(hml.indexOf('{{bootStatusText}}') >= 0);
    dynClasses.forEach(function (cls) {
      assert.ok(css.indexOf('.' + cls + ' ') >= 0 || css.indexOf('.' + cls + '{') >= 0, 'missing CSS .' + cls);
    });
    var staticMatches = hml.match(staticClassRe) || [];
    staticMatches.forEach(function (m) {
      var cls = m.slice(7, -1);
      assert.ok(css.indexOf('.' + cls + ' ') >= 0 || css.indexOf('.' + cls + '{') >= 0, 'missing static CSS .' + cls);
    });
  });

  var now = 30000;
  var timers = h.makeVirtualTimers(function () { return now; });
  var rx = null;
  var rectPage = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    timers: timers, nowFn: function () { return now; },
    platform: { p2pClient: { registerReceiver: function (cb) { rx = cb; cb.onSuccess(); }, send: function (_m, cb) { cb.onSendResult(207); } } }
  });
  rectPage.onInit();
  rectPage.onReady();
  timers.fireByDelay(200);
  rx.onReceiveMessage({ data: h.encodeNav02B64(1, 250, 0x81, 0) }); // maneuverId=3 ('←')
  assert.equal(rectPage.maneuverGlyph, '←');
  assert.equal(rectPage.showCanvas, true);
  assert.equal(rectPage.showNavBody, true);
  assert.ok(rectPage.canvasH <= 125);

  rectPage.onToggleStepList();
  assert.equal(rectPage.stepListVisible, true);
  assert.equal(rectPage.showCanvas, false);
  assert.equal(rectPage.showNavBody, false);
  rectPage.onToggleStepList();
  assert.equal(rectPage.showCanvas, true);
  assert.equal(rectPage.showNavBody, true);

  rectPage.onRotateScreen(); // 90 deg: ALL 4 styles use vertical column inside 28% width
  var expectedLandBox = {
    MAP_VISUAL: 'speed-col-land', ARROW_MINIMAL: 'speed-col-land',
    LANE_HUD_3D: 'speed-col-land', RADAR_SPLIT_SPORT: 'radar-box-land'
  };
  for (var si = 0; si < 4; si += 1) {
    assert.equal(rectPage.speedBoxClass, expectedLandBox[rectPage.watchStyle]);
    assert.equal(rectPage.speedValClass, 'speed-val-land');
    assert.equal(rectPage.limitBadgeClass, 'limit-badge-land');
    assert.equal(rectPage.etaValClass, 'eta-val-land');
    rectPage.onCycleStyle();
  }
  assert.equal(rectPage.maneuverGlyph, '↑');
  assert.equal(rectPage.showSpeedBefore, false);
  assert.equal(rectPage.showSpeedAfter, true);

  rectPage.onRotateScreen(); // 180 deg
  assert.equal(rectPage.maneuverGlyph, '→');
  assert.equal(rectPage.showSpeedBefore, true);
  assert.equal(rectPage.showSpeedAfter, false);

  rectPage.onRotateScreen(); // 270 deg
  assert.equal(rectPage.speedBoxClass, 'speed-col-land');
  assert.equal(rectPage.maneuverGlyph, '↓');
  assert.equal(rectPage.showSpeedBefore, true);
  assert.equal(rectPage.showSpeedAfter, false);
  rectPage.onDestroy();

  [0, 90, 180, 270].forEach(function (deg) {
    var layout = safeAreaMod.computeSafeLayout('ROUND', 466, 466, 233, deg, 'AUTO_ECO');
    var phys = uiMod.computePhysicalStage('ROUND', 466, 466, layout, 38);
    var maxTopChord = safeAreaMod.computeRoundChordWidth(466, phys.padY, 16);
    var maxBotChord = safeAreaMod.computeRoundChordWidth(466, 466 - phys.padY, 16);
    var maxMidChord = safeAreaMod.computeRoundChordWidth(466, phys.padY + 30, 16);
    assert.ok(phys.topRowW > 0 && phys.topRowW <= maxTopChord);
    assert.ok(phys.bottomBarW > 0 && phys.bottomBarW <= maxBotChord);
    assert.ok(phys.midRowW > 0 && phys.midRowW <= maxMidChord);
    assert.ok(phys.canvasH <= 105, 'Round canvasH must stay compact inside 372px innerH');
    assert.ok(Math.sqrt(Math.pow(phys.topRowW / 2, 2) + Math.pow(233 - phys.padY, 2)) < 233);
    assert.ok(Math.sqrt(Math.pow(phys.midRowW / 2, 2) + Math.pow(233 - (phys.padY + 30), 2)) < 233);
  });
});
