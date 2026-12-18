'use strict';
// Pure ES5.1 ViewModel -> ace_engine_lite reactive data binder for Huawei Lite Wearable (M13).
// Precomputes simple booleans/classes so HML avoids complex expressions on JerryScript.

var uiMod = require('../ui_helpers.js');
var safeAreaMod = require('../generated/safe_area.js');
var lunarMod = require('../generated/lunar.js');
var fsmHelpers = require('../generated/fsm_helpers.js');

function copyPlainFields(src) {
  var dst = {};
  var keys = Object.keys(src);
  for (var i = 0; i < keys.length; i += 1) dst[keys[i]] = src[keys[i]];
  return dst;
}

function setIfChanged(ctx, key, val) {
  if (ctx[key] !== val) ctx[key] = val;
}

function syncSplashFlags(ctx) {
  var isIdle = ctx.phase === 'IDLE';
  setIfChanged(ctx, 'showSplash', Boolean(ctx.bootSplashVisible && isIdle));
  setIfChanged(ctx, 'showIdle', Boolean(!ctx.bootSplashVisible && isIdle));
  setIfChanged(ctx, 'showNav', !isIdle);
}

function buildInitialData(archetype, screenW, screenH, cornerRadiusPx, nowMs) {
  var layout = safeAreaMod.computeSafeLayout(archetype, screenW, screenH, cornerRadiusPx, 0, 'AUTO_ECO');
  var phys = uiMod.computePhysicalStage(archetype, screenW, screenH, layout, 38);
  return {
    archetype: archetype,
    targetLabel: archetype === 'ROUND' ? 'Round · 466' : 'Watch Fit 5 · 408',
    bootSplashVisible: true,
    showSplash: true,
    showIdle: false,
    showNav: false,
    bootStatusText: 'Đang kết nối Navi2...',
    phase: 'IDLE',
    watchStyle: 'MAP_VISUAL',
    styleLabel: uiMod.STYLE_LABELS.MAP_VISUAL,
    rotationDeg: 0,
    isLandscape: false,
    showSpeedBefore: false,
    showSpeedAfter: true,
    navLayoutClass: 'nav-port',
    mapColClass: 'col-full',
    hudColClass: 'col-full',
    arrowClass: 'arrow-md',
    speedBoxClass: 'speed-row',
    speedValClass: 'speed-val',
    limitBadgeClass: 'limit-badge',
    limitTxtClass: 'limit-txt',
    etaValClass: 'eta-val',
    powerMode: 'AUTO_ECO',
    powerLabel: uiMod.POWER_LABELS.AUTO_ECO,
    bgColor: layout.bgColor,
    stageW: phys.stageW,
    stageH: phys.stageH,
    padX: phys.padX,
    padY: phys.padY,
    topRowW: phys.topRowW,
    midRowW: phys.midRowW,
    bottomBarW: phys.bottomBarW,
    canvasW: phys.canvasW,
    canvasH: phys.canvasH,
    clockPx: uiMod.clampClockPx(layout.clockPx),
    accentColor: '#00E5FF',
    clockText: fsmHelpers.formatVnClock(nowMs),
    lunarLine: lunarMod.formatLunarIdleLine(nowMs),
    distanceText: '--',
    streetText: 'Chờ lộ trình từ điện thoại',
    maneuverGlyph: '●',
    maneuverLabel: 'Theo lộ trình',
    nextManeuverText: '',
    showLaneNext: false,
    speedKph: 0,
    speedLimitKph: 0,
    hasSpeedLimit: false,
    speedLimitBorder: '#94A3B8',
    zoneBadge: '',
    hasZoneBadge: false,
    etaText: '--',
    remKmText: '--',
    autoEcoPill: false,
    ecoPillText: 'Eco · Map bật khi sắp rẽ',
    linkState: 'IDLE',
    showLinkWarn: false,
    watchDetached: false,
    rainLock: false,
    rainPillText: 'KHÓA',
    showCanvas: false,
    showNavBody: true,
    showBottomBar: false,
    stepListVisible: false,
    steps: [],
    callVisible: false,
    callAppName: '',
    callCaller: '',
    callBannerPct: 38,
    callBannerH: phys.callBannerH
  };
}

function applyViewModel(ctx, vm, screenW, screenH, tracker) {
  var mInfo = uiMod.getManeuverInfo(vm.maneuverId, vm.roundaboutExit);
  var nextInfo = vm.nextManeuverId > 0 ? uiMod.getManeuverInfo(vm.nextManeuverId, 0) : null;
  var rotGlyph = uiMod.rotateManeuverGlyph(mInfo.glyph, vm.rotationDeg);
  var nextTxt = nextInfo
    ? 'Tiếp: ' + uiMod.rotateManeuverGlyph(nextInfo.glyph, vm.rotationDeg) + ' ' + nextInfo.label
    : '';
  var zoneTxt = uiMod.buildZoneBadge(vm.camType, vm.camDistM, vm.zoneFlags);
  var showCanvas = vm.phase !== 'IDLE' &&
    !vm.stepListVisible &&
    vm.watchStyle !== 'ARROW_MINIMAL' &&
    !(vm.watchStyle === 'MAP_VISUAL' && vm.autoEcoPill);
  var phys = uiMod.computePhysicalStage(ctx.archetype, screenW, screenH, vm.layout, vm.callAlert.bannerHeightPct);
  var land = Boolean(vm.layout.isLandscape);
  var speedBefore = vm.rotationDeg === 180 || vm.rotationDeg === 270;
  var isRadar = vm.watchStyle === 'RADAR_SPLIT_SPORT';
  var speedBoxClass = land
    ? (isRadar ? 'radar-box-land' : 'speed-col-land')
    : (isRadar ? 'radar-box' : 'speed-row');

  setIfChanged(ctx, 'phase', vm.phase);
  syncSplashFlags(ctx);
  setIfChanged(ctx, 'watchStyle', vm.watchStyle);
  setIfChanged(ctx, 'styleLabel', uiMod.STYLE_LABELS[vm.watchStyle] || vm.watchStyle);
  setIfChanged(ctx, 'rotationDeg', vm.rotationDeg);
  setIfChanged(ctx, 'isLandscape', land);
  setIfChanged(ctx, 'showSpeedBefore', speedBefore);
  setIfChanged(ctx, 'showSpeedAfter', !speedBefore);
  setIfChanged(ctx, 'navLayoutClass', land ? 'nav-land' : 'nav-port');
  setIfChanged(ctx, 'mapColClass', land ? 'col-map-land' : 'col-full');
  setIfChanged(ctx, 'hudColClass', land ? 'col-hud-land' : 'col-full');
  setIfChanged(ctx, 'arrowClass', vm.watchStyle === 'ARROW_MINIMAL' ? 'arrow-lg' : 'arrow-md');
  setIfChanged(ctx, 'speedBoxClass', speedBoxClass);
  setIfChanged(ctx, 'speedValClass', land ? 'speed-val-land' : 'speed-val');
  setIfChanged(ctx, 'limitBadgeClass', land ? 'limit-badge-land' : 'limit-badge');
  setIfChanged(ctx, 'limitTxtClass', land ? 'limit-txt-land' : 'limit-txt');
  setIfChanged(ctx, 'etaValClass', land ? 'eta-val-land' : 'eta-val');
  setIfChanged(ctx, 'powerMode', vm.powerMode);
  setIfChanged(ctx, 'powerLabel', uiMod.POWER_LABELS[vm.powerMode] || vm.powerMode);
  setIfChanged(ctx, 'bgColor', vm.layout.bgColor);
  setIfChanged(ctx, 'stageW', phys.stageW);
  setIfChanged(ctx, 'stageH', phys.stageH);
  setIfChanged(ctx, 'padX', phys.padX);
  setIfChanged(ctx, 'padY', phys.padY);
  setIfChanged(ctx, 'topRowW', phys.topRowW);
  setIfChanged(ctx, 'midRowW', phys.midRowW);
  setIfChanged(ctx, 'bottomBarW', phys.bottomBarW);
  setIfChanged(ctx, 'canvasW', phys.canvasW);
  setIfChanged(ctx, 'canvasH', phys.canvasH);
  setIfChanged(ctx, 'clockPx', uiMod.clampClockPx(vm.layout.clockPx));
  setIfChanged(ctx, 'accentColor', vm.accentColor);
  setIfChanged(ctx, 'clockText', vm.clockText);
  setIfChanged(ctx, 'lunarLine', vm.lunarLine);
  setIfChanged(ctx, 'distanceText', vm.distanceText);
  setIfChanged(ctx, 'streetText', vm.streetText || (vm.phase === 'IDLE' ? 'Chờ lộ trình từ điện thoại' : ''));
  setIfChanged(ctx, 'maneuverGlyph', rotGlyph);
  setIfChanged(ctx, 'maneuverLabel', mInfo.label);
  setIfChanged(ctx, 'nextManeuverText', nextTxt);
  setIfChanged(ctx, 'showLaneNext', Boolean(vm.watchStyle === 'LANE_HUD_3D' && nextTxt.length > 0));
  setIfChanged(ctx, 'speedKph', vm.speedKph);
  setIfChanged(ctx, 'speedLimitKph', vm.speedLimitKph);
  setIfChanged(ctx, 'hasSpeedLimit', vm.speedLimitKph > 0);
  setIfChanged(ctx, 'speedLimitBorder', vm.speedLimitBorder);
  setIfChanged(ctx, 'zoneBadge', zoneTxt);
  setIfChanged(ctx, 'hasZoneBadge', zoneTxt.length > 0);
  setIfChanged(ctx, 'etaText', vm.etaText);
  setIfChanged(ctx, 'remKmText', vm.remKmText);
  setIfChanged(ctx, 'autoEcoPill', vm.autoEcoPill);
  setIfChanged(ctx, 'linkState', vm.linkState);
  setIfChanged(ctx, 'showLinkWarn', vm.linkState !== 'OK' && vm.linkState !== 'IDLE');
  setIfChanged(ctx, 'watchDetached', vm.watchDetached);
  setIfChanged(ctx, 'rainLock', vm.rainLock);
  setIfChanged(ctx, 'rainPillText', vm.rainLock ? 'MƯA' : 'KHÓA');
  setIfChanged(ctx, 'showCanvas', showCanvas);
  setIfChanged(ctx, 'showNavBody', !vm.stepListVisible);
  setIfChanged(ctx, 'showBottomBar', vm.showBottomBar);
  setIfChanged(ctx, 'stepListVisible', vm.stepListVisible);
  setIfChanged(ctx, 'callVisible', vm.callAlert.visible);
  setIfChanged(ctx, 'callAppName', vm.callAlert.appName);
  setIfChanged(ctx, 'callCaller', vm.callAlert.caller);
  setIfChanged(ctx, 'callBannerPct', vm.callAlert.bannerHeightPct);
  setIfChanged(ctx, 'callBannerH', phys.callBannerH);

  if (tracker.lastStepsRev !== vm.stepsRev) {
    tracker.lastStepsRev = vm.stepsRev;
    ctx.steps = uiMod.formatStepItems(vm.steps);
  }
}

module.exports = {
  copyPlainFields: copyPlainFields,
  setIfChanged: setIfChanged,
  syncSplashFlags: syncSplashFlags,
  buildInitialData: buildInitialData,
  applyViewModel: applyViewModel
};
