"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.POWER_MODES = exports.ROTATIONS_DEG = exports.WATCH_STYLES = void 0;
exports.normalizeRotation = normalizeRotation;
exports.computeRectCornerInset = computeRectCornerInset;
exports.computeRoundChordWidth = computeRoundChordWidth;
exports.computeSafeLayout = computeSafeLayout;
exports.projectVectorFrameToCanvas = projectVectorFrameToCanvas;
exports.getStateAccentColor = getStateAccentColor;
exports.getSpeedLimitBorderColor = getSpeedLimitBorderColor;
exports.WATCH_STYLES = [
    'MAP_VISUAL', 'ARROW_MINIMAL', 'LANE_HUD_3D', 'RADAR_SPLIT_SPORT'
];
exports.ROTATIONS_DEG = [0, 90, 180, 270];
exports.POWER_MODES = ['ALWAYS_ON', 'AUTO_ECO', 'DIM_SLEEP', 'TRUE_BLACK_OLED'];
var RECT_CORNER_RATIO = 0.293;
var RECT_CORNER_PAD = 6;
var ROUND_PAD_PX = 16;
var COLOR_OLED_BLACK = '#000000';
var COLOR_CRUISE = '#00E5FF';
var COLOR_PREPARE = '#FFB300';
var COLOR_TURN = '#00E676';
var COLOR_ALERT = '#FF1744';
var COLOR_REF_LIMIT = '#94A3B8';
function clamp(val, lo, hi) {
    if (val < lo)
        return lo;
    if (val > hi)
        return hi;
    return val;
}
function normalizeRotation(deg) {
    if (deg === 90 || deg === 180 || deg === 270)
        return deg;
    return 0;
}
function computeRectCornerInset(cornerRadiusPx) {
    var rc = cornerRadiusPx > 0 ? cornerRadiusPx : 0;
    return Math.ceil(RECT_CORNER_RATIO * rc) + RECT_CORNER_PAD;
}
function computeRoundChordWidth(diameterPx, yPx, padPx) {
    var pad = typeof padPx === 'number' ? padPx : ROUND_PAD_PX;
    var r = diameterPx / 2;
    var dy = yPx - r;
    var inner = r * r - dy * dy;
    if (inner <= 0)
        return 0;
    var chord = Math.floor(2 * Math.sqrt(inner) - 2 * pad);
    return chord > 0 ? chord : 0;
}
function computeSafeLayout(archetype, screenW, screenH, cornerRadiusPx, rotationDeg, _powerMode) {
    var rot = normalizeRotation(rotationDeg);
    var isLandscape = rot === 90 || rot === 270;
    var width = isLandscape ? screenH : screenW;
    var height = isLandscape ? screenW : screenH;
    var padX = ROUND_PAD_PX;
    var padY = ROUND_PAD_PX;
    var canvasBox;
    if (archetype === 'RECT') {
        var inset = computeRectCornerInset(cornerRadiusPx);
        padX = inset;
        padY = inset;
        var innerW = Math.max(64, width - 2 * padX);
        var innerH = Math.max(64, height - 2 * padY);
        canvasBox = isLandscape
            ? { x: padX, y: padY, w: Math.floor(innerW * 0.72), h: innerH }
            : { x: padX, y: padY + Math.floor(innerH * 0.16), w: innerW, h: Math.floor(innerH * 0.56) };
    }
    else {
        var diam = width < height ? width : height;
        var safeR = Math.max(32, diam / 2 - ROUND_PAD_PX);
        var side = Math.floor(safeR * 1.4142);
        var left = Math.floor((width - side) / 2);
        var top = Math.floor((height - side) / 2);
        canvasBox = { x: left, y: top, w: side, h: side };
    }
    var wRef = archetype === 'ROUND' ? 466 : 408;
    var baseDim = width < height ? width : height;
    var scale = baseDim / wRef;
    return {
        archetype: archetype,
        rotationDeg: rot,
        isLandscape: isLandscape,
        width: width,
        height: height,
        padX: padX,
        padY: padY,
        bgColor: COLOR_OLED_BLACK,
        splitPct: archetype === 'RECT' && isLandscape ? [72, 28] : null,
        canvasBox: canvasBox,
        clockPx: clamp(Math.round(26 * scale), 24, 36),
        distancePx: clamp(Math.round(64 * scale), 44, 76),
        streetPx: clamp(Math.round(24 * scale), 18, 30),
        speedPx: clamp(Math.round(34 * scale), 24, 44),
        lineHeightVnPct: 125
    };
}
function mapIsoCoord(val, center, halfSpan, invert) {
    var clamped = clamp(val, -127, 127);
    var ratio = clamped / 127.0;
    return Math.round(invert ? center - ratio * halfSpan : center + ratio * halfSpan);
}
function projectVectorFrameToCanvas(frame, viewport, maxRoutePts) {
    var ptCap = typeof maxRoutePts === 'number' ? clamp(maxRoutePts, 0, 90) : 45;
    var cx = viewport.x + viewport.w / 2;
    var cy = viewport.y + viewport.h / 2;
    var halfSpan = (viewport.w < viewport.h ? viewport.w : viewport.h) / 2;
    var route = [];
    var srcPts = frame.routePts || [];
    var routeCount = srcPts.length < ptCap ? srcPts.length : ptCap;
    for (var i = 0; i < routeCount; i += 1) {
        var p = srcPts[i];
        route.push({ x: mapIsoCoord(p[0], cx, halfSpan, false), y: mapIsoCoord(p[1], cy, halfSpan, true) });
    }
    var sideSegs = [];
    var srcSegs = frame.sideSegs || [];
    var segCount = srcSegs.length < 40 ? srcSegs.length : 40;
    for (var j = 0; j < segCount; j += 1) {
        var s = srcSegs[j];
        sideSegs.push({
            x1: mapIsoCoord(s[0], cx, halfSpan, false), y1: mapIsoCoord(s[1], cy, halfSpan, true),
            x2: mapIsoCoord(s[2], cx, halfSpan, false), y2: mapIsoCoord(s[3], cy, halfSpan, true)
        });
    }
    var pois = [];
    var srcPois = frame.pois || [];
    var poiCount = srcPois.length < 6 ? srcPois.length : 6;
    for (var k = 0; k < poiCount; k += 1) {
        var q = srcPois[k];
        pois.push({ x: mapIsoCoord(q[0], cx, halfSpan, false), y: mapIsoCoord(q[1], cy, halfSpan, true), camType: q[2] });
    }
    return { route: route, sideSegs: sideSegs, pois: pois };
}
function getStateAccentColor(speedExceeded, offRoute, maneuverDistM) {
    if (speedExceeded || offRoute)
        return COLOR_ALERT;
    if (maneuverDistM <= 80)
        return COLOR_TURN;
    if (maneuverDistM <= 250)
        return COLOR_PREPARE;
    return COLOR_CRUISE;
}
function getSpeedLimitBorderColor(verified) {
    return verified ? COLOR_ALERT : COLOR_REF_LIMIT;
}
