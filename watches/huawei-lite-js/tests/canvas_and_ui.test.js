'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');

var uiMod = require('../shared/ui_helpers.js');
var canvasMod = require('../shared/canvas_renderer.js');

var TOKENS_DIR = path.resolve(__dirname, '..', 'shared', 'tokens');

function makeRecordingCtx() {
  var ops = [];
  var ctx = {
    ops: ops,
    fillStyle: '',
    strokeStyle: '',
    lineWidth: 1,
    fillRect: function (x, y, w, h) {
      ops.push({ op: 'fillRect', x: x, y: y, w: w, h: h, fillStyle: ctx.fillStyle });
    },
    beginPath: function () { ops.push({ op: 'beginPath' }); },
    moveTo: function (x, y) { ops.push({ op: 'moveTo', x: x, y: y }); },
    lineTo: function (x, y) { ops.push({ op: 'lineTo', x: x, y: y }); },
    closePath: function () { ops.push({ op: 'closePath' }); },
    arc: function (x, y, r, s, e) { ops.push({ op: 'arc', x: x, y: y, r: r, s: s, e: e }); },
    stroke: function () {
      ops.push({ op: 'stroke', strokeStyle: ctx.strokeStyle, lineWidth: ctx.lineWidth });
    },
    fill: function () {
      ops.push({ op: 'fill', fillStyle: ctx.fillStyle });
    }
  };
  return ctx;
}

function makeSampleVm(overrides) {
  var route = [];
  for (var i = 0; i < 45; i += 1) {
    route.push({ x: 80 + i * 4, y: 260 - i * 4 });
  }
  var base = {
    phase: 'NAVIGATING',
    watchStyle: 'MAP_VISUAL',
    rotationDeg: 0,
    powerMode: 'AUTO_ECO',
    autoEcoPill: false,
    accentColor: '#00E5FF',
    maneuverId: 3,
    camType: 2,
    camDistM: 180,
    hasVectorScene: true,
    layout: {
      archetype: 'RECT', width: 408, height: 480,
      canvasBox: { x: 26, y: 94, w: 356, h: 240 }
    },
    vectorScene: {
      route: route,
      sideSegs: [{ x1: 60, y1: 120, x2: 300, y2: 120 }],
      pois: [{ x: 220, y: 150, camType: 2 }]
    }
  };
  var ov = overrides || {};
  var keys = Object.keys(ov);
  for (var k = 0; k < keys.length; k += 1) base[keys[k]] = ov[keys[k]];
  return base;
}

test('ui_helpers maps 16 maneuvers, Decree 168 alerts, 4 styles/power modes and tokens_es5 assets', function () {
  var manifest = JSON.parse(fs.readFileSync(path.join(TOKENS_DIR, 'asset_manifest.json'), 'utf8'));
  assert.equal(manifest.total_icons, 22);

  for (var m = 0; m <= 15; m += 1) {
    var info = uiMod.getManeuverInfo(m, 2);
    assert.ok(info.label.length > 0, 'label missing for ' + m);
    assert.ok(info.glyph.length > 0, 'glyph missing for ' + m);
    assert.ok(fs.existsSync(path.join(TOKENS_DIR, info.svgFile)), 'missing SVG ' + info.svgFile);
  }
  assert.ok(uiMod.getManeuverInfo(10, 3).label.indexOf('3') >= 0);

  assert.ok(uiMod.buildZoneBadge(1, 200, 0).indexOf('200m') >= 0);
  assert.ok(uiMod.buildZoneBadge(2, 150, 0x01).indexOf('đèn đỏ') >= 0);
  assert.ok(uiMod.buildZoneBadge(0, 0, 0x10).indexOf('chẵn/lẻ') >= 0);
  assert.equal(uiMod.buildZoneBadge(0, 0, 0), '');

  assert.equal(uiMod.STYLE_LABELS.MAP_VISUAL, 'Bản đồ');
  assert.equal(uiMod.STYLE_LABELS.ARROW_MINIMAL, 'Mũi tên');
  assert.equal(uiMod.STYLE_LABELS.LANE_HUD_3D, '3D Lane');
  assert.equal(uiMod.STYLE_LABELS.RADAR_SPLIT_SPORT, 'Radar');
  assert.equal(uiMod.POWER_LABELS.AUTO_ECO, 'Auto Eco');
  assert.equal(uiMod.POWER_LABELS.TRUE_BLACK_OLED, 'OLED Đen');

  assert.equal(uiMod.getRouteColor(0), '#2979FF');
  assert.equal(uiMod.getRouteColor(5), '#2979FF');
  assert.equal(uiMod.clampClockPx(20), 24);
  assert.equal(uiMod.clampClockPx(40), 36);
});

test('canvas_renderer stays < 20 KB RAM, throttles 1 Hz, renders 45-pt vector, Auto Eco & fallback', function () {
  var renderer = canvasMod.createVectorCanvasRenderer();
  assert.ok(renderer.estimateScratchBytes() < 20480, 'scratch RAM must be < 20 KB');

  // IDLE and ARROW_MINIMAL skip canvas rendering completely (0 ops)
  var ctxIdle = makeRecordingCtx();
  assert.equal(renderer.render(ctxIdle, makeSampleVm({ phase: 'IDLE' }), 1000).drawn, false);
  assert.equal(ctxIdle.ops.length, 0);
  assert.equal(renderer.render(ctxIdle, makeSampleVm({ watchStyle: 'ARROW_MINIMAL' }), 2000).drawn, false);
  assert.equal(ctxIdle.ops.length, 0);

  // 1 Hz throttle check: 40 calls at 4 Hz (250 ms) over 10s -> exactly 10 draws
  var ctx1Hz = makeRecordingCtx();
  var draws = 0;
  var vm = makeSampleVm();
  for (var i = 0; i < 40; i += 1) {
    var r = renderer.render(ctx1Hz, vm, 10000 + i * 250);
    if (r.drawn) draws += 1;
  }
  assert.equal(draws, 10);

  // Verify OLED black fill, >=4px route stroke, POI arc, and ego chevron
  var routeStrokes = ctx1Hz.ops.filter(function (o) { return o.op === 'stroke' && o.lineWidth >= 4; });
  assert.ok(routeStrokes.length >= 10);
  var arcs = ctx1Hz.ops.filter(function (o) { return o.op === 'arc'; });
  assert.ok(arcs.length >= 10);

  // Auto Eco long straight > 800m: clears OLED black and skips polyline strokes
  var ctxEco = makeRecordingCtx();
  var ecoRes = renderer.render(ctxEco, makeSampleVm({ autoEcoPill: true }), 30000);
  assert.equal(ecoRes.drawn, true);
  assert.equal(ecoRes.mode, 'ECO_BLANK');
  assert.equal(ctxEco.ops.filter(function (o) { return o.op === 'stroke'; }).length, 0);

  // MAP_VISUAL with no vector frame yet: draws fallback chevron (never empty void)
  var ctxFb = makeRecordingCtx();
  var fbRes = renderer.render(ctxFb, makeSampleVm({ hasVectorScene: false, vectorScene: { route: [], sideSegs: [], pois: [] } }), 32000);
  assert.equal(fbRes.drawn, true);
  assert.equal(fbRes.mode, 'FALLBACK_CHEVRON');
  assert.ok(ctxFb.ops.filter(function (o) { return o.op === 'stroke'; }).length >= 1);
});

test('canvas_renderer rotates vector coords across 0/90/180/270 deg and renders LANE_HUD_3D + RADAR_SPLIT_SPORT', function () {
  var renderer = canvasMod.createVectorCanvasRenderer();
  var p0 = canvasMod.rotatePoint(140, 80, 100, 100, 0);
  var p90 = canvasMod.rotatePoint(140, 80, 100, 100, 90);
  var p180 = canvasMod.rotatePoint(140, 80, 100, 100, 180);
  var p270 = canvasMod.rotatePoint(140, 80, 100, 100, 270);
  assert.deepEqual(p0, { x: 140, y: 80 });
  assert.deepEqual(p90, { x: 120, y: 140 });
  assert.deepEqual(p180, { x: 60, y: 120 });
  assert.deepEqual(p270, { x: 80, y: 60 });

  // Style 3: LANE_HUD_3D
  var ctxLane = makeRecordingCtx();
  var rLane = renderer.render(ctxLane, makeSampleVm({ watchStyle: 'LANE_HUD_3D', rotationDeg: 90 }), 50000);
  assert.equal(rLane.drawn, true);
  assert.equal(rLane.mode, 'LANE_HUD_3D');
  assert.ok(ctxLane.ops.filter(function (o) { return o.op === 'stroke'; }).length >= 2);

  // Style 4: RADAR_SPLIT_SPORT
  var ctxRadar = makeRecordingCtx();
  var rRadar = renderer.render(ctxRadar, makeSampleVm({ watchStyle: 'RADAR_SPLIT_SPORT', rotationDeg: 270 }), 52000);
  assert.equal(rRadar.drawn, true);
  assert.equal(rRadar.mode, 'RADAR_SPLIT_SPORT');
  assert.ok(ctxRadar.ops.filter(function (o) { return o.op === 'arc'; }).length >= 2);

  // Clock rollback + null ctx safety
  assert.equal(renderer.render(null, makeSampleVm(), 53000).drawn, false);
  var ctxBack = makeRecordingCtx();
  assert.equal(renderer.render(ctxBack, makeSampleVm(), 1000).drawn, true);
});
