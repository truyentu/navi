'use strict';
// Design-token consumer for Xiaomi Vela (Band 9 CAPSULE & Band 9 Pro BANDPRO).

var TOKENS = require('./generated/tokens_es5.js');
var ASSET_MANIFEST = require('./generated/asset_manifest.json');

var WATCH_STYLES = TOKENS.watch_styles;
var ROTATIONS = TOKENS.rotations_deg;
var POWER_MODES = ['ALWAYS_ON', 'AUTO_ECO', 'DIM_SLEEP', 'TRUE_BLACK_OLED'];

var STYLE_LABELS = {
  MAP_VISUAL: 'Bản đồ',
  ARROW_MINIMAL: 'HUD Rẽ',
  LANE_HUD_3D: 'Làn 3D',
  RADAR_SPLIT_SPORT: 'Radar'
};

var POWER_LABELS = {
  ALWAYS_ON: 'SÁNG',
  AUTO_ECO: 'ECO',
  DIM_SLEEP: 'MỜ',
  TRUE_BLACK_OLED: 'OLED'
};

var MANEUVER_VISUALS = {
  0: { glyph: '●', label: 'Theo lộ trình' },
  1: { glyph: '↑', label: 'Đi thẳng' },
  2: { glyph: '↖', label: 'Chếch trái' },
  3: { glyph: '←', label: 'Rẽ trái' },
  4: { glyph: '↙', label: 'Gấp trái' },
  5: { glyph: '↗', label: 'Chếch phải' },
  6: { glyph: '→', label: 'Rẽ phải' },
  7: { glyph: '↘', label: 'Gấp phải' },
  8: { glyph: '↺', label: 'Quay đầu trái' },
  9: { glyph: '↻', label: 'Quay đầu phải' },
  10: { glyph: '◎', label: 'Vòng xuyến' },
  11: { glyph: '↖', label: 'Đi làn trái' },
  12: { glyph: '↗', label: 'Đi làn phải' },
  13: { glyph: '⤤', label: 'Nhập làn' },
  14: { glyph: '★', label: 'Đến đích' },
  15: { glyph: '⚑', label: 'Đi bộ đoạn cuối' }
};

var MANEUVER_MAP = {};
var ALERT_MAP = {};
(ASSET_MANIFEST.assets || []).forEach(function (item) {
  if (item.kind === 'maneuver') MANEUVER_MAP[item.maneuver_id] = item;
  if (item.kind === 'alert') ALERT_MAP[item.wire_ref] = item;
});

var CAM_LABELS = { 0: '', 1: 'Cam tốc độ', 2: 'Cam đèn đỏ', 3: 'Cấm rẽ/làn', 4: 'Khu CSGT' };
var CALL_APPS = { 1: 'Zalo', 2: 'Messenger', 3: 'Telegram', 4: 'Viber', 5: 'WhatsApp', 6: 'Cuộc gọi' };

var TARGET_SPECS = {
  CAPSULE: {
    width: 192, height: 490, cornerRadiusPx: 0, dpr: 1.0,
    mapPortrait: [176, 200], mapLandscape: [148, 172]
  },
  BANDPRO: {
    width: 336, height: 480, cornerRadiusPx: 48, dpr: 2.1,
    mapPortrait: [200, 200], mapLandscape: [172, 172]
  }
};

function normalizeRotation(deg) {
  var v = Number(deg) || 0;
  return ROTATIONS.indexOf(v) >= 0 ? v : 0;
}

function clamp(val, lo, hi) { return Math.max(lo, Math.min(hi, val)); }

function computeLayout(target, rotationDeg, powerMode) {
  var key = String(target || 'CAPSULE').toUpperCase();
  var spec = TARGET_SPECS[key] || TARGET_SPECS.CAPSULE;
  var rot = normalizeRotation(rotationDeg);
  var isLandscape = rot === 90 || rot === 270;
  var arch = TOKENS.archetypes;
  var colors = TOKENS.colors;

  var capInsetPx = key === 'CAPSULE' ? Math.ceil(arch.CAPSULE.cap_inset_ratio * spec.width) : 0;
  var cornerInsetPx = key === 'BANDPRO'
    ? Math.ceil(arch.RECT.corner_inset_ratio * spec.cornerRadiusPx) + arch.RECT.corner_inset_pad_px
    : 0;
  var padY = key === 'CAPSULE' ? (isLandscape ? 8 : capInsetPx) : cornerInsetPx;
  var padX = key === 'CAPSULE' ? (isLandscape ? capInsetPx : 8) : cornerInsetPx;
  var mapDims = isLandscape ? spec.mapLandscape : spec.mapPortrait;

  var bgColor = colors.bg_oled_black;
  if (powerMode !== 'TRUE_BLACK_OLED' && isLandscape && key === 'CAPSULE') {
    bgColor = arch.LANDSCAPE_MOUNT.capsule_hud_solid_bg;
  }

  var typo = TOKENS.typography;
  var scale = key === 'CAPSULE' ? 0.72 : 0.88;
  return {
    target: key, rotationDeg: rot, isLandscape: isLandscape,
    width: isLandscape ? spec.height : spec.width, height: isLandscape ? spec.width : spec.height,
    dpr: spec.dpr, capInsetPx: capInsetPx, cornerInsetPx: cornerInsetPx,
    padY: padY, padX: padX, mapW: mapDims[0], mapH: mapDims[1], bgColor: bgColor,
    columnsPct: key === 'CAPSULE' && isLandscape ? arch.LANDSCAPE_MOUNT.capsule_columns_pct : null,
    splitPct: key === 'BANDPRO' && isLandscape ? arch.LANDSCAPE_MOUNT.rect_split_pct : null,
    stackPct: key === 'CAPSULE' && !isLandscape ? arch.CAPSULE.stack_pct : null,
    clockPx: clamp(Math.round(typo.clock_px.default * scale), typo.clock_px.min, typo.clock_px.max),
    distancePx: clamp(Math.round(typo.distance_px.base * scale), typo.distance_px.min, typo.distance_px.max),
    streetPx: clamp(Math.round(typo.street_px.base * scale), typo.street_px.min, typo.street_px.max),
    speedPx: clamp(Math.round(typo.speed_px.base * scale), typo.speed_px.min, typo.speed_px.max),
    lineHeightVnPct: typo.line_height_vn_pct
  };
}

function getManeuverIconFile(maneuverId) {
  var item = MANEUVER_MAP[maneuverId] || MANEUVER_MAP[0];
  return item ? item.svg_file : 'icons-svg/nav_00_none.svg';
}

function getManeuverVisual(maneuverId, roundaboutExit) {
  var base = MANEUVER_VISUALS[maneuverId] || MANEUVER_VISUALS[0];
  var label = base.label;
  if (maneuverId === 10 && roundaboutExit > 0) label = 'Lối ra ' + roundaboutExit;
  return { glyph: base.glyph, label: label };
}

function getAlertIconFile(camType, zoneFlags) {
  var zf = zoneFlags || 0;
  if (camType >= 1 && camType <= 4) {
    var cam = ALERT_MAP['cam_type=' + camType];
    return cam ? cam.svg_file : '';
  }
  if ((zf & 0x30) && ALERT_MAP['zone_flags.b4_b5']) return ALERT_MAP['zone_flags.b4_b5'].svg_file;
  if ((zf & 0x0E) && ALERT_MAP['cam_type=3']) return ALERT_MAP['cam_type=3'].svg_file;
  if ((zf & 0x01) && ALERT_MAP['zone_flags.b0']) return ALERT_MAP['zone_flags.b0'].svg_file;
  return '';
}

function getStateAccentColor(stateFlags, maneuverDistM) {
  var c = TOKENS.colors;
  if (stateFlags && (stateFlags.speedExceeded || stateFlags.offRoute)) return c.state_alert_red;
  if (maneuverDistM <= 80) return c.state_turn_green;
  if (maneuverDistM <= 250) return c.state_prepare_amber;
  return c.state_cruise_cyan;
}

function getSpeedLimitBorderColor(verified) {
  return verified ? TOKENS.colors.limit_verified_border : TOKENS.colors.limit_reference_border;
}

function formatDistanceText(meters) {
  var m = Math.max(0, Math.round(meters || 0));
  return m >= 1000 ? (m / 1000).toFixed(1) + ' km' : m + ' m';
}

function getZoneBadgeText(camType, camDistM, zoneFlags) {
  var zf = zoneFlags || 0;
  if (camType >= 1 && camType <= 4) return CAM_LABELS[camType] + (camDistM > 0 ? ' ' + camDistM + 'm' : '');
  if (zf & 0x02) return 'Cấm rẽ trái';
  if (zf & 0x04) return 'Cấm rẽ phải';
  if (zf & 0x08) return 'Cấm vượt';
  if (zf & 0x10) return 'Đỗ chẵn/lẻ';
  if (zf & 0x20) return 'Cấm giờ cao điểm';
  if (zf & 0x01) return 'Khu dân cư';
  return '';
}

module.exports = {
  TOKENS: TOKENS, WATCH_STYLES: WATCH_STYLES, ROTATIONS: ROTATIONS, POWER_MODES: POWER_MODES,
  STYLE_LABELS: STYLE_LABELS, POWER_LABELS: POWER_LABELS, CALL_APPS: CALL_APPS,
  computeLayout: computeLayout, getManeuverIconFile: getManeuverIconFile,
  getManeuverVisual: getManeuverVisual, getAlertIconFile: getAlertIconFile,
  getStateAccentColor: getStateAccentColor, getSpeedLimitBorderColor: getSpeedLimitBorderColor,
  formatDistanceText: formatDistanceText, getZoneBadgeText: getZoneBadgeText
};
