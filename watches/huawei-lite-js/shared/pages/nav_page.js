'use strict';
// Single-codebase Huawei Lite Wearable FA Model page controller (ES5.1).
// Shared by entry-rect (Watch Fit 5 408*480) & entry-round (466*466).
// Safe-Boot invariant: onInit() runs pure RAM init < 50 ms; P2pClient registers via setTimeout(200).
// Canvas invariant: <canvas> renders strictly <= 1 Hz (< 20 KB scratch); text countdown runs 4 Hz (250 ms) in NAV only.

var bootMod = require('../boot.js');
var bridgeMod = require('../p2p_bridge.js');
var canvasMod = require('../canvas_renderer.js');
var uiMod = require('../ui_helpers.js');
var safeAreaMod = require('../generated/safe_area.js');
var lunarMod = require('../generated/lunar.js');
var fsmHelpers = require('../generated/fsm_helpers.js');

var NAV_TICK_MS = 250; // 4 Hz text countdown (>= 200 ms gate floor)
var IDLE_TICK_MS = 60000; // 1/min clock & lunar refresh in IDLE

function copyPlainFields(src) {
  var dst = {};
  var keys = Object.keys(src);
  for (var i = 0; i < keys.length; i += 1) dst[keys[i]] = src[keys[i]];
  return dst;
}

function buildInitialData(archetype, screenW, screenH, cornerRadiusPx, nowMs) {
  var layout = safeAreaMod.computeSafeLayout(archetype, screenW, screenH, cornerRadiusPx, 0, 'AUTO_ECO');
  var box = layout.canvasBox;
  return {
    archetype: archetype,
    targetLabel: archetype === 'ROUND' ? 'Round · 466' : 'Watch Fit 5 · 408',
    bootSplashVisible: true,
    bootStatusText: 'Đang kết nối Navi2...',
    phase: 'IDLE',
    watchStyle: 'MAP_VISUAL',
    styleLabel: uiMod.STYLE_LABELS.MAP_VISUAL,
    rotationDeg: 0,
    rotClass: 'rot-0',
    isLandscape: false,
    powerMode: 'AUTO_ECO',
    powerLabel: uiMod.POWER_LABELS.AUTO_ECO,
    bgColor: layout.bgColor,
    stageW: layout.width,
    stageH: layout.height,
    padX: layout.padX,
    padY: layout.padY,
    canvasW: box.w,
    canvasH: box.h,
    clockPx: uiMod.clampClockPx(layout.clockPx),
    accentColor: '#00E5FF',
    clockText: fsmHelpers.formatVnClock(nowMs),
    lunarLine: lunarMod.formatLunarIdleLine(nowMs),
    distanceText: '--',
    streetText: 'Chờ lộ trình từ điện thoại',
    maneuverGlyph: '●',
    maneuverLabel: 'Theo lộ trình',
    nextManeuverText: '',
    speedKph: 0,
    speedLimitKph: 0,
    speedLimitBorder: '#94A3B8',
    zoneBadge: '',
    etaText: '--',
    remKmText: '--',
    autoEcoPill: false,
    ecoPillText: 'Eco · Map bật khi sắp rẽ',
    linkState: 'IDLE',
    watchDetached: false,
    rainLock: false,
    showCanvas: false,
    showBottomBar: false,
    stepListVisible: false,
    steps: [],
    callVisible: false,
    callAppName: '',
    callCaller: '',
    callBannerPct: 38
  };
}

function setIfChanged(ctx, key, val) {
  if (ctx[key] !== val) ctx[key] = val;
}

function applyViewModel(ctx, vm, tracker) {
  var mInfo = uiMod.getManeuverInfo(vm.maneuverId, vm.roundaboutExit);
  var nextInfo = vm.nextManeuverId > 0 ? uiMod.getManeuverInfo(vm.nextManeuverId, 0) : null;
  var showCanvas = vm.phase !== 'IDLE' &&
    vm.watchStyle !== 'ARROW_MINIMAL' &&
    !(vm.watchStyle === 'MAP_VISUAL' && vm.autoEcoPill);
  var box = vm.layout.canvasBox;

  setIfChanged(ctx, 'phase', vm.phase);
  setIfChanged(ctx, 'watchStyle', vm.watchStyle);
  setIfChanged(ctx, 'styleLabel', uiMod.STYLE_LABELS[vm.watchStyle] || vm.watchStyle);
  setIfChanged(ctx, 'rotationDeg', vm.rotationDeg);
  setIfChanged(ctx, 'rotClass', 'rot-' + String(vm.rotationDeg));
  setIfChanged(ctx, 'isLandscape', vm.layout.isLandscape);
  setIfChanged(ctx, 'powerMode', vm.powerMode);
  setIfChanged(ctx, 'powerLabel', uiMod.POWER_LABELS[vm.powerMode] || vm.powerMode);
  setIfChanged(ctx, 'bgColor', vm.layout.bgColor);
  setIfChanged(ctx, 'stageW', vm.layout.width);
  setIfChanged(ctx, 'stageH', vm.layout.height);
  setIfChanged(ctx, 'padX', vm.layout.padX);
  setIfChanged(ctx, 'padY', vm.layout.padY);
  setIfChanged(ctx, 'canvasW', box.w);
  setIfChanged(ctx, 'canvasH', box.h);
  setIfChanged(ctx, 'clockPx', uiMod.clampClockPx(vm.layout.clockPx));
  setIfChanged(ctx, 'accentColor', vm.accentColor);
  setIfChanged(ctx, 'clockText', vm.clockText);
  setIfChanged(ctx, 'lunarLine', vm.lunarLine);
  setIfChanged(ctx, 'distanceText', vm.distanceText);
  setIfChanged(ctx, 'streetText', vm.streetText || (vm.phase === 'IDLE' ? 'Chờ lộ trình từ điện thoại' : ''));
  setIfChanged(ctx, 'maneuverGlyph', mInfo.glyph);
  setIfChanged(ctx, 'maneuverLabel', mInfo.label);
  setIfChanged(ctx, 'nextManeuverText', nextInfo ? 'Tiếp: ' + nextInfo.glyph + ' ' + nextInfo.label : '');
  setIfChanged(ctx, 'speedKph', vm.speedKph);
  setIfChanged(ctx, 'speedLimitKph', vm.speedLimitKph);
  setIfChanged(ctx, 'speedLimitBorder', vm.speedLimitBorder);
  setIfChanged(ctx, 'zoneBadge', uiMod.buildZoneBadge(vm.camType, vm.camDistM, vm.zoneFlags));
  setIfChanged(ctx, 'etaText', vm.etaText);
  setIfChanged(ctx, 'remKmText', vm.remKmText);
  setIfChanged(ctx, 'autoEcoPill', vm.autoEcoPill);
  setIfChanged(ctx, 'linkState', vm.linkState);
  setIfChanged(ctx, 'watchDetached', vm.watchDetached);
  setIfChanged(ctx, 'rainLock', vm.rainLock);
  setIfChanged(ctx, 'showCanvas', showCanvas);
  setIfChanged(ctx, 'showBottomBar', vm.showBottomBar);
  setIfChanged(ctx, 'stepListVisible', vm.stepListVisible);
  setIfChanged(ctx, 'callVisible', vm.callAlert.visible);
  setIfChanged(ctx, 'callAppName', vm.callAlert.appName);
  setIfChanged(ctx, 'callCaller', vm.callAlert.caller);
  setIfChanged(ctx, 'callBannerPct', vm.callAlert.bannerHeightPct);

  if (tracker.lastStepsRev !== vm.stepsRev) {
    tracker.lastStepsRev = vm.stepsRev;
    ctx.steps = uiMod.formatStepItems(vm.steps);
  }
}

function createLiteNavPage(opts) {
  var cfg = opts || {};
  var archetype = cfg.archetype === 'ROUND' ? 'ROUND' : 'RECT';
  var screenW = typeof cfg.screenW === 'number' ? cfg.screenW : (archetype === 'ROUND' ? 466 : 408);
  var screenH = typeof cfg.screenH === 'number' ? cfg.screenH : (archetype === 'ROUND' ? 466 : 480);
  var cornerRadiusPx = typeof cfg.cornerRadiusPx === 'number' ? cfg.cornerRadiusPx : (archetype === 'ROUND' ? 233 : 68);
  var nowFn = typeof cfg.nowFn === 'function' ? cfg.nowFn : function () { return Date.now(); };
  var timers = cfg.timers || {
    setTimeout: setTimeout, clearTimeout: clearTimeout,
    setInterval: setInterval, clearInterval: clearInterval
  };

  var bootCtrl = null;
  var bridge = null;
  var renderer = canvasMod.createVectorCanvasRenderer();
  var tickTimerId = null;
  var tickPeriodMs = 0;
  var isVisible = true;
  var tracker = { lastStepsRev: -1 };
  var initial = buildInitialData(archetype, screenW, screenH, cornerRadiusPx, nowFn());

  function stopTickTimer() {
    if (tickTimerId !== null) {
      timers.clearInterval(tickTimerId);
      tickTimerId = null;
      tickPeriodMs = 0;
    }
  }

  function paintCanvas(pageCtx, vm, ts, force) {
    if (!pageCtx.showCanvas || !pageCtx.$refs || !pageCtx.$refs.navCanvas) return;
    if (typeof pageCtx.$refs.navCanvas.getContext !== 'function') return;
    try {
      var c2d = pageCtx.$refs.navCanvas.getContext('2d');
      renderer.render(c2d, vm, ts, force);
    } catch (_e) {}
  }

  function syncTickRate(pageCtx, phase) {
    if (!bridge || !isVisible) { stopTickTimer(); return; }
    var desired = phase === 'NAVIGATING' ? NAV_TICK_MS : IDLE_TICK_MS;
    if (tickPeriodMs === desired && tickTimerId !== null) return;
    stopTickTimer();
    tickPeriodMs = desired;
    tickTimerId = timers.setInterval(function () {
      pageCtx.runTick(nowFn());
    }, desired);
  }

  function syncUi(pageCtx, ts, forceCanvas) {
    if (!bridge) return;
    var vm = bridge.getViewModel();
    applyViewModel(pageCtx, vm, tracker);
    syncTickRate(pageCtx, vm.phase);
    paintCanvas(pageCtx, vm, ts, forceCanvas);
  }

  return {
    data: copyPlainFields(initial),

    onInit: function () {
      var fresh = buildInitialData(archetype, screenW, screenH, cornerRadiusPx, nowFn());
      var keys = Object.keys(fresh);
      for (var i = 0; i < keys.length; i += 1) this[keys[i]] = fresh[keys[i]];
    },

    runDeferredBoot: function () {
      var self = this;
      if (bridge) return;
      bridge = bridgeMod.createP2pBridge({
        archetype: archetype, screenW: screenW, screenH: screenH, cornerRadiusPx: cornerRadiusPx,
        platform: cfg.platform, timers: timers, nowFn: nowFn,
        onRegistered: function (ok) {
          if (!ok) setIfChanged(self, 'bootStatusText', 'Chưa kết nối Huawei Health');
          if (bootCtrl) bootCtrl.markReady(ok ? 'p2p_registered' : 'p2p_failed');
        },
        onViewUpdate: function (vm) {
          if (bootCtrl && vm.phase !== 'IDLE') bootCtrl.markReady('frame_received');
          var ts = nowFn();
          applyViewModel(self, vm, tracker);
          syncTickRate(self, vm.phase);
          paintCanvas(self, vm, ts, false);
        }
      });
      bridge.start();
      syncUi(self, nowFn(), false);
    },

    onReady: function () {
      var self = this;
      if (bootCtrl) return;
      bootCtrl = bootMod.createSafeBootController({
        timers: timers,
        onRegisterP2p: function () { self.runDeferredBoot(); },
        onSplashStateChange: function (visible) { setIfChanged(self, 'bootSplashVisible', visible); },
        onBootError: function () { setIfChanged(self, 'bootStatusText', 'Chế độ chờ offline'); }
      });
      bootCtrl.schedule();
    },

    onShow: function () {
      isVisible = true;
      if (bridge) this.runTick(nowFn());
    },

    onHide: function () {
      isVisible = false;
      stopTickTimer();
    },

    onBackPress: function () {
      if (this.stepListVisible && bridge) {
        bridge.fsm.toggleStepList();
        syncUi(this, nowFn(), false);
        return true;
      }
      return false;
    },

    onDestroy: function () {
      stopTickTimer();
      if (bootCtrl) { bootCtrl.destroy(); bootCtrl = null; }
      if (bridge) { bridge.stop(); bridge = null; }
    },

    runTick: function (overrideMs) {
      if (!bridge) return;
      var ts = typeof overrideMs === 'number' ? overrideMs : nowFn();
      bridge.tick(ts);
      syncUi(this, ts, false);
    },

    getTickPeriodMs: function () { return tickPeriodMs; },
    onCycleStyle: function () { if (bridge) { var ts = nowFn(); bridge.fsm.cycleWatchStyle(ts); syncUi(this, ts, true); } },
    onToggleStepList: function () { if (bridge) { bridge.fsm.toggleStepList(); syncUi(this, nowFn(), false); } },
    onRotateScreen: function () { if (bridge) { var ts = nowFn(); bridge.fsm.rotateNext(); syncUi(this, ts, true); } },
    onCyclePowerMode: function () { if (bridge) { bridge.fsm.cyclePowerMode(); syncUi(this, nowFn(), false); } },
    onToggleRainLock: function () { if (bridge) { bridge.fsm.setRainLock(!this.rainLock); syncUi(this, nowFn(), false); } },
    onMuteCall: function () { if (bridge) { bridge.fsm.muteCallAlert(); syncUi(this, nowFn(), false); } },
    onReportSpeedCam: function () { if (bridge) bridge.fsm.reportSpeedCam(); },
    onStopNav: function () { if (bridge) { bridge.fsm.stopNav(); syncUi(this, nowFn(), false); } },
    onWatchDetach: function () { if (bridge) { bridge.fsm.detachWatch(); syncUi(this, nowFn(), false); } },
    onResyncTrip: function () { if (bridge) { bridge.fsm.resyncTrip(); syncUi(this, nowFn(), false); } },
    onCycleRouteColor: function () { renderer.cycleRouteColor(); syncUi(this, nowFn(), true); },
    onCanvasTap: function () { if (bridge) bridge.triggerTemporaryWake(4000, nowFn()); }
  };
}

module.exports = {
  NAV_TICK_MS: NAV_TICK_MS,
  IDLE_TICK_MS: IDLE_TICK_MS,
  createLiteNavPage: createLiteNavPage
};
