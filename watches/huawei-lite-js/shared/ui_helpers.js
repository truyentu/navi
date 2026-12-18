'use strict';
// Vietnamese UI formatting, physical Lite Wearable viewport clamping & design-token helpers (ES5.1).
// Consumes filtered tokens_es5.js synced from contracts/design-tokens/tokens.json.

var tokens = require('./tokens/tokens_es5.js');
var safeAreaMod = require('./generated/safe_area.js');

var COMPASS_GLYPHS = ['↑', '↗', '→', '↘', '↓', '↙', '←', '↖'];

var STYLE_LABELS = {
  MAP_VISUAL: 'Bản đồ',
  ARROW_MINIMAL: 'Mũi tên',
  LANE_HUD_3D: '3D Lane',
  RADAR_SPLIT_SPORT: 'Radar'
};

var POWER_LABELS = {
  ALWAYS_ON: 'Luôn sáng',
  AUTO_ECO: 'Auto Eco',
  DIM_SLEEP: 'Mờ ngủ',
  TRUE_BLACK_OLED: 'OLED Đen'
};

var MANEUVER_TABLE = [
  { glyph: '●', label: 'Theo lộ trình', svgFile: 'icons-svg/nav_00_none.svg' },
  { glyph: '↑', label: 'Đi thẳng', svgFile: 'icons-svg/nav_01_straight.svg' },
  { glyph: '↖', label: 'Chếch trái', svgFile: 'icons-svg/nav_02_slight_left.svg' },
  { glyph: '←', label: 'Rẽ trái', svgFile: 'icons-svg/nav_03_left.svg' },
  { glyph: '↙', label: 'Quặt trái', svgFile: 'icons-svg/nav_04_sharp_left.svg' },
  { glyph: '↗', label: 'Chếch phải', svgFile: 'icons-svg/nav_05_slight_right.svg' },
  { glyph: '→', label: 'Rẽ phải', svgFile: 'icons-svg/nav_06_right.svg' },
  { glyph: '↘', label: 'Quặt phải', svgFile: 'icons-svg/nav_07_sharp_right.svg' },
  { glyph: '↺', label: 'Quay đầu trái', svgFile: 'icons-svg/nav_08_uturn_left.svg' },
  { glyph: '↻', label: 'Quay đầu phải', svgFile: 'icons-svg/nav_09_uturn_right.svg' },
  { glyph: '⟳', label: 'Vòng xuyến', svgFile: 'icons-svg/nav_10_roundabout.svg' },
  { glyph: '↖', label: 'Giữ làn trái', svgFile: 'icons-svg/nav_11_keep_left.svg' },
  { glyph: '↗', label: 'Giữ làn phải', svgFile: 'icons-svg/nav_12_keep_right.svg' },
  { glyph: '⑂', label: 'Nhập làn', svgFile: 'icons-svg/nav_13_merge.svg' },
  { glyph: '⚑', label: 'Đã tới đích', svgFile: 'icons-svg/nav_14_arrive.svg' },
  { glyph: '⚲', label: 'Đi bộ chặng cuối', svgFile: 'icons-svg/nav_15_walk_last_mile.svg' }
];

var CAM_LABELS = ['', 'Camera phạt nguội', 'Camera đèn đỏ', 'Cấm rẽ / Làn', 'Khu CSGT'];

function getManeuverInfo(maneuverId, roundaboutExit) {
  var idx = typeof maneuverId === 'number' && maneuverId >= 0 && maneuverId < MANEUVER_TABLE.length
    ? Math.floor(maneuverId) : 0;
  var base = MANEUVER_TABLE[idx];
  var label = base.label;
  if (idx === 10 && typeof roundaboutExit === 'number' && roundaboutExit > 0) {
    label = 'Vòng xuyến lối ' + String(roundaboutExit);
  }
  return { glyph: base.glyph, label: label, svgFile: base.svgFile };
}

function buildZoneBadge(camType, camDistM, zoneFlags) {
  var parts = [];
  if (camType >= 1 && camType <= 4) {
    var camTxt = CAM_LABELS[camType];
    if (camDistM > 0) camTxt += ' ' + String(Math.round(camDistM)) + 'm';
    parts.push(camTxt);
  }
  var zf = typeof zoneFlags === 'number' ? zoneFlags : 0;
  if (zf & 0x01) parts.push('Khu dân cư');
  if (zf & 0x02) parts.push('Cấm rẽ trái');
  if (zf & 0x04) parts.push('Cấm rẽ phải');
  if (zf & 0x08) parts.push('Cấm vượt');
  if (zf & 0x10) parts.push('Cấm đỗ chẵn/lẻ');
  if (zf & 0x20) parts.push('Giờ cao điểm');
  return parts.join(' · ');
}

function getRouteColor(colorIdx) {
  var palette = tokens && tokens.colors && tokens.colors.route_palette
    ? tokens.colors.route_palette : ['#2979FF'];
  var i = typeof colorIdx === 'number' && isFinite(colorIdx) ? Math.floor(colorIdx) : 0;
  var norm = ((i % palette.length) + palette.length) % palette.length;
  return palette[norm];
}

function clampClockPx(px) {
  var cfg = tokens && tokens.typography && tokens.typography.clock_px
    ? tokens.typography.clock_px : { default: 26, min: 24, max: 36 };
  var v = typeof px === 'number' && isFinite(px) ? Math.round(px) : cfg.default;
  if (v < cfg.min) return cfg.min;
  if (v > cfg.max) return cfg.max;
  return v;
}

function formatStepItems(steps) {
  var out = [];
  var list = Array.isArray(steps) ? steps : [];
  for (var i = 0; i < list.length; i += 1) {
    var st = list[i];
    var info = getManeuverInfo(st.maneuverId, 0);
    var dist = st.distM >= 1000
      ? (st.distM / 1000).toFixed(1) + ' km'
      : String(Math.max(0, Math.round(st.distM))) + ' m';
    out.push({
      id: i,
      text: info.glyph + ' ' + dist + ' · ' + String(st.street || '')
    });
  }
  return out;
}

function rotateManeuverGlyph(glyph, rotationDeg) {
  var idx = COMPASS_GLYPHS.indexOf(glyph);
  if (idx < 0) return glyph;
  var step = rotationDeg === 90 ? 2 : (rotationDeg === 180 ? 4 : (rotationDeg === 270 ? 6 : 0));
  return COMPASS_GLYPHS[(idx + step) % 8];
}

function computePhysicalStage(archetype, screenW, screenH, layout, callBannerPct) {
  // ace_engine_lite API 6 renders inside fixed physical screenW*screenH (408*480 / 466*466)
  // without CSS transform:rotate. Lock stageW/stageH to physical bounds, compute chord-safe
  // widths for ROUND via M1-W2 safe_area, and size canvasH to stay strictly within innerH.
  var basePadX = layout && typeof layout.padX === 'number' ? layout.padX : 16;
  var basePadY = layout && typeof layout.padY === 'number' ? layout.padY : 16;
  var box = layout && layout.canvasBox ? layout.canvasBox : { w: screenW - 32, h: 176 };
  var isLand = Boolean(layout && layout.isLandscape);
  var padX = basePadX;
  var padY = basePadY;
  var innerW = Math.max(64, screenW - 2 * padX);
  var innerH = Math.max(64, screenH - 2 * padY);
  var topRowW = innerW;
  var midRowW = innerW;
  var bottomBarW = innerW;
  var canvasW;
  var canvasH;

  if (archetype === 'ROUND') {
    var diam = screenW < screenH ? screenW : screenH;
    var roundPad = basePadX > 0 ? basePadX : 16;
    padX = roundPad;
    padY = Math.max(roundPad, Math.round(diam * 0.10));
    innerH = Math.max(64, screenH - 2 * padY);
    topRowW = Math.max(120, safeAreaMod.computeRoundChordWidth(diam, padY, roundPad));
    bottomBarW = Math.max(120, safeAreaMod.computeRoundChordWidth(diam, diam - padY, roundPad));
    midRowW = Math.max(topRowW, safeAreaMod.computeRoundChordWidth(diam, padY + 38, roundPad));
    canvasW = Math.min(box.w, Math.floor(midRowW * (isLand ? 0.62 : 0.60)));
    canvasH = Math.min(box.h, Math.floor(innerH * (isLand ? 0.36 : 0.30)));
  } else if (isLand) {
    canvasW = Math.min(box.w, Math.floor(innerW * 0.68));
    canvasH = Math.min(box.h, Math.floor(innerH * 0.40));
  } else {
    canvasW = Math.min(box.w, innerW);
    canvasH = Math.min(box.h, Math.floor(innerH * 0.33));
  }
  var pct = typeof callBannerPct === 'number' && callBannerPct >= 35 && callBannerPct <= 40 ? callBannerPct : 38;
  return {
    stageW: screenW,
    stageH: screenH,
    padX: padX,
    padY: padY,
    topRowW: topRowW,
    midRowW: midRowW,
    bottomBarW: bottomBarW,
    canvasW: Math.max(64, canvasW),
    canvasH: Math.max(64, canvasH),
    callBannerH: Math.round((screenH * pct) / 100)
  };
}

module.exports = {
  TOKENS: tokens,
  STYLE_LABELS: STYLE_LABELS,
  POWER_LABELS: POWER_LABELS,
  getManeuverInfo: getManeuverInfo,
  rotateManeuverGlyph: rotateManeuverGlyph,
  buildZoneBadge: buildZoneBadge,
  getRouteColor: getRouteColor,
  clampClockPx: clampClockPx,
  formatStepItems: formatStepItems,
  computePhysicalStage: computePhysicalStage
};
