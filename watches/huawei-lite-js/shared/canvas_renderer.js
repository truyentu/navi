'use strict';
// Huawei Lite Wearable 1 Hz Vector <canvas> renderer (ES5.1, < 20 KB RAM budget).
// Uses pre-allocated scratch arrays and sin/cos LUT for 0/90/180/270 deg rotation
// with isotropic viewport scaling and zero per-frame array/object churn on JerryScript.

var uiHelpers = require('./ui_helpers.js');

var CANVAS_MIN_INTERVAL_MS = 1000; // Strict 1 Hz ceiling for Lite Wearable <canvas>
var MAX_ROUTE_PTS = 45;
var SCRATCH_CAPACITY = 90;
var COS_LUT = { 0: 1, 90: 0, 180: -1, 270: 0 };
var SIN_LUT = { 0: 0, 90: 1, 180: 0, 270: -1 };

var COLOR_OLED_BLACK = '#000000';
var COLOR_SIDE_ROAD = '#475569';
var COLOR_LANE_DIM = '#334155';
var COLOR_POI_CAM = '#FF1744';
var COLOR_POI_WARN = '#FFB300';
var COLOR_RADAR_RING = '#1E293B';
var ROUTE_STROKE_PX = 5;

function normalizeDeg(deg) {
  if (deg === 90 || deg === 180 || deg === 270) return deg;
  return 0;
}

function rotatePoint(x, y, cx, cy, deg) {
  var rot = normalizeDeg(deg);
  var cosA = COS_LUT[rot];
  var sinA = SIN_LUT[rot];
  var dx = x - cx;
  var dy = y - cy;
  return {
    x: Math.round(cx + dx * cosA - dy * sinA),
    y: Math.round(cy + dx * sinA + dy * cosA)
  };
}

function moveRot(ctx, cx, cy, dx, dy, cosA, sinA) {
  ctx.moveTo(Math.round(cx + dx * cosA - dy * sinA), Math.round(cy + dx * sinA + dy * cosA));
}

function lineRot(ctx, cx, cy, dx, dy, cosA, sinA) {
  ctx.lineTo(Math.round(cx + dx * cosA - dy * sinA), Math.round(cy + dx * sinA + dy * cosA));
}

function drawEgoChevron(ctx, cx, cy, offX, offY, cosA, sinA, accentColor) {
  ctx.fillStyle = accentColor || '#00E5FF';
  ctx.beginPath();
  moveRot(ctx, cx, cy, offX, offY - 11, cosA, sinA);
  lineRot(ctx, cx, cy, offX + 9, offY + 9, cosA, sinA);
  lineRot(ctx, cx, cy, offX, offY + 4, cosA, sinA);
  lineRot(ctx, cx, cy, offX - 9, offY + 9, cosA, sinA);
  ctx.closePath();
  ctx.fill();
}

function drawFallbackChevron(ctx, cx, cy, halfMin, cosA, sinA, accentColor) {
  var span = Math.round(halfMin * 0.48);
  var wing = Math.round(span * 0.65);
  var neck = Math.round(span * 0.3);
  ctx.strokeStyle = accentColor || '#00E5FF';
  ctx.lineWidth = 6;
  ctx.beginPath();
  moveRot(ctx, cx, cy, 0, span, cosA, sinA);
  lineRot(ctx, cx, cy, 0, -span, cosA, sinA);
  moveRot(ctx, cx, cy, -wing, -neck, cosA, sinA);
  lineRot(ctx, cx, cy, 0, -span, cosA, sinA);
  lineRot(ctx, cx, cy, wing, -neck, cosA, sinA);
  ctx.stroke();
}

function drawLaneHud3d(ctx, cx, cy, halfMin, cosA, sinA, accentColor, maneuverId) {
  var topY = -Math.round(halfMin * 0.72);
  var botY = Math.round(halfMin * 0.76);
  var topHalf = Math.round(halfMin * 0.36);
  var botHalf = Math.round(halfMin * 0.82);
  ctx.strokeStyle = COLOR_LANE_DIM;
  ctx.lineWidth = 3;
  ctx.beginPath();
  moveRot(ctx, cx, cy, -topHalf, topY, cosA, sinA);
  lineRot(ctx, cx, cy, -botHalf, botY, cosA, sinA);
  moveRot(ctx, cx, cy, topHalf, topY, cosA, sinA);
  lineRot(ctx, cx, cy, botHalf, botY, cosA, sinA);
  moveRot(ctx, cx, cy, 0, topY, cosA, sinA);
  lineRot(ctx, cx, cy, 0, botY, cosA, sinA);
  ctx.stroke();

  var bias = 0;
  if (maneuverId === 2 || maneuverId === 3 || maneuverId === 4 || maneuverId === 11) bias = -1;
  else if (maneuverId === 5 || maneuverId === 6 || maneuverId === 7 || maneuverId === 12) bias = 1;
  var laneTopX = Math.round(bias * topHalf * 0.55);
  var laneBotX = Math.round(bias * botHalf * 0.55);
  ctx.strokeStyle = accentColor || '#00E5FF';
  ctx.lineWidth = ROUTE_STROKE_PX;
  ctx.beginPath();
  moveRot(ctx, cx, cy, laneBotX, botY - 8, cosA, sinA);
  lineRot(ctx, cx, cy, laneTopX, topY + 10, cosA, sinA);
  ctx.stroke();
  drawEgoChevron(ctx, cx, cy, laneBotX, botY - 14, cosA, sinA, accentColor);
}

function drawRadarSplit(ctx, cx, cy, halfMin, cosA, sinA, accentColor, camType) {
  var maxR = Math.max(24, Math.round(halfMin * 0.84));
  ctx.strokeStyle = COLOR_RADAR_RING;
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.arc(cx, cy, maxR, 0, 6.2832);
  ctx.stroke();
  ctx.beginPath();
  ctx.arc(cx, cy, Math.round(maxR * 0.55), 0, 6.2832);
  ctx.stroke();

  if (camType > 0) {
    var blipDy = -Math.round(maxR * 0.65);
    var bx = Math.round(cx - blipDy * sinA);
    var by = Math.round(cy + blipDy * cosA);
    ctx.fillStyle = camType === 2 ? COLOR_POI_CAM : COLOR_POI_WARN;
    ctx.beginPath();
    ctx.arc(bx, by, 8, 0, 6.2832);
    ctx.fill();
  }
  drawEgoChevron(ctx, cx, cy, 0, 0, cosA, sinA, accentColor);
}

function createVectorCanvasRenderer(opts) {
  var cfg = opts || {};
  var minIntervalMs = typeof cfg.minIntervalMs === 'number' && cfg.minIntervalMs >= 1000
    ? cfg.minIntervalMs : CANVAS_MIN_INTERVAL_MS;
  var scratchX = new Array(SCRATCH_CAPACITY);
  var scratchY = new Array(SCRATCH_CAPACITY);
  for (var z = 0; z < SCRATCH_CAPACITY; z += 1) {
    scratchX[z] = 0;
    scratchY[z] = 0;
  }

  var lastDrawMs = -1;
  var drawCount = 0;
  var routeColorIdx = 0;

  function render(ctx, vm, nowMs, forceRedraw, renderSize) {
    if (!ctx || !vm || vm.phase === 'IDLE' || vm.watchStyle === 'ARROW_MINIMAL') {
      return { drawn: false, mode: 'SKIPPED', drawCount: drawCount };
    }
    var ts = typeof nowMs === 'number' && isFinite(nowMs) ? nowMs : 0;
    if (lastDrawMs >= 0 && ts < lastDrawMs) lastDrawMs = -1;
    if (!forceRedraw && lastDrawMs >= 0 && (ts - lastDrawMs) < minIntervalMs) {
      return { drawn: false, mode: 'THROTTLED_1HZ', drawCount: drawCount };
    }

    var box = vm.layout && vm.layout.canvasBox
      ? vm.layout.canvasBox
      : { x: 0, y: 0, w: 300, h: 220 };
    var srcW = box.w > 0 ? box.w : 300;
    var srcH = box.h > 0 ? box.h : 220;
    var w = renderSize && typeof renderSize.w === 'number' && renderSize.w > 0 ? renderSize.w : srcW;
    var h = renderSize && typeof renderSize.h === 'number' && renderSize.h > 0 ? renderSize.h : srcH;
    var srcCx = box.x + srcW / 2;
    var srcCy = box.y + srcH / 2;
    var srcHalf = (srcW < srcH ? srcW : srcH) / 2;
    var dstHalf = (w < h ? w : h) / 2;
    var scale = srcHalf > 0 ? dstHalf / srcHalf : 1;

    var cx = Math.round(w / 2);
    var cy = Math.round(h / 2);
    var halfMin = Math.round(dstHalf);
    var rot = normalizeDeg(vm.rotationDeg);
    var cosA = COS_LUT[rot];
    var sinA = SIN_LUT[rot];

    ctx.fillStyle = COLOR_OLED_BLACK;
    ctx.fillRect(0, 0, w, h);
    lastDrawMs = ts;
    drawCount += 1;

    if (vm.watchStyle === 'LANE_HUD_3D') {
      drawLaneHud3d(ctx, cx, cy, halfMin, cosA, sinA, vm.accentColor, vm.maneuverId);
      return { drawn: true, mode: 'LANE_HUD_3D', drawCount: drawCount };
    }
    if (vm.watchStyle === 'RADAR_SPLIT_SPORT') {
      drawRadarSplit(ctx, cx, cy, halfMin, cosA, sinA, vm.accentColor, vm.camType);
      return { drawn: true, mode: 'RADAR_SPLIT_SPORT', drawCount: drawCount };
    }
    if (vm.autoEcoPill) {
      return { drawn: true, mode: 'ECO_BLANK', drawCount: drawCount };
    }

    var scene = vm.vectorScene || { route: [], sideSegs: [], pois: [] };
    var route = scene.route || [];
    if (!vm.hasVectorScene || route.length === 0) {
      drawFallbackChevron(ctx, cx, cy, halfMin, cosA, sinA, vm.accentColor);
      return { drawn: true, mode: 'FALLBACK_CHEVRON', drawCount: drawCount };
    }

    // 1. Side street segments (isotropically scaled into rendered canvas)
    var sideSegs = scene.sideSegs || [];
    var segCount = sideSegs.length < 40 ? sideSegs.length : 40;
    if (segCount > 0) {
      ctx.strokeStyle = COLOR_SIDE_ROAD;
      ctx.lineWidth = 2;
      ctx.beginPath();
      for (var s = 0; s < segCount; s += 1) {
        var sg = sideSegs[s];
        moveRot(ctx, cx, cy, (sg.x1 - srcCx) * scale, (sg.y1 - srcCy) * scale, cosA, sinA);
        lineRot(ctx, cx, cy, (sg.x2 - srcCx) * scale, (sg.y2 - srcCy) * scale, cosA, sinA);
      }
      ctx.stroke();
    }

    // 2. Main route polyline (<= 45 points) using pre-allocated scratch buffers
    var ptCount = route.length < MAX_ROUTE_PTS ? route.length : MAX_ROUTE_PTS;
    for (var i = 0; i < ptCount; i += 1) {
      var p = route[i];
      var rdx = (p.x - srcCx) * scale;
      var rdy = (p.y - srcCy) * scale;
      scratchX[i] = Math.round(cx + rdx * cosA - rdy * sinA);
      scratchY[i] = Math.round(cy + rdx * sinA + rdy * cosA);
    }
    var routeColor = uiHelpers.getRouteColor(routeColorIdx);
    if (ptCount === 1) {
      ctx.fillStyle = routeColor;
      ctx.beginPath();
      ctx.arc(scratchX[0], scratchY[0], 4, 0, 6.2832);
      ctx.fill();
    } else {
      ctx.strokeStyle = routeColor;
      ctx.lineWidth = ROUTE_STROKE_PX;
      ctx.beginPath();
      ctx.moveTo(scratchX[0], scratchY[0]);
      for (var j = 1; j < ptCount; j += 1) {
        ctx.lineTo(scratchX[j], scratchY[j]);
      }
      ctx.stroke();
    }

    // 3. Speed-cam / hazard POI markers
    var pois = scene.pois || [];
    var poiCount = pois.length < 6 ? pois.length : 6;
    for (var k = 0; k < poiCount; k += 1) {
      var q = pois[k];
      var qdx = (q.x - srcCx) * scale;
      var qdy = (q.y - srcCy) * scale;
      ctx.fillStyle = q.camType === 2 ? COLOR_POI_CAM : COLOR_POI_WARN;
      ctx.beginPath();
      ctx.arc(Math.round(cx + qdx * cosA - qdy * sinA), Math.round(cy + qdx * sinA + qdy * cosA), 5, 0, 6.2832);
      ctx.fill();
    }

    // 4. Ego chevron at center
    drawEgoChevron(ctx, cx, cy, 0, 0, cosA, sinA, vm.accentColor);
    return { drawn: true, mode: 'VECTOR_MAP', drawCount: drawCount };
  }

  return {
    render: render,
    cycleRouteColor: function () { routeColorIdx = (routeColorIdx + 1) % 5; return uiHelpers.getRouteColor(routeColorIdx); },
    resetThrottle: function () { lastDrawMs = -1; },
    getDrawCount: function () { return drawCount; },
    estimateScratchBytes: function () { return SCRATCH_CAPACITY * 2 * 8 + 512; }
  };
}

module.exports = {
  CANVAS_MIN_INTERVAL_MS: CANVAS_MIN_INTERVAL_MS,
  MAX_ROUTE_PTS: MAX_ROUTE_PTS,
  rotatePoint: rotatePoint,
  createVectorCanvasRenderer: createVectorCanvasRenderer
};
