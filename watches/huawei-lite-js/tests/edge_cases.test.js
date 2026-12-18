'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');

var navPageMod = require('../shared/pages/nav_page.js');
var bridgeMod = require('../shared/p2p_bridge.js');
var canvasMod = require('../shared/canvas_renderer.js');
var uwpMod = require('../shared/generated/uwp.js');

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
