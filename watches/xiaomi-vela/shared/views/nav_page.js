'use strict';
// Xiaomi Vela QuickApp page controller for Band 9 (CAPSULE) & Band 9 Pro (BANDPRO).
// Safe-Boot invariant: onInit() initializes pure RAM state (< 50 ms), zero file/IPC/image decode.
// Battery invariant: 5 Hz (200 ms) tick runs ONLY during NAVIGATING; IDLE uses 60 s clock refresh.

var velaBridgeMod = require('../vela_bridge.js');
var layoutMod = require('../layout_tokens.js');
var lunarMod = require('../lunar.js');

var BOOT_DEFER_MS = 50;
var COUNTDOWN_TICK_MS = 200; // 5 Hz during NAVIGATING only
var IDLE_TICK_MS = 60000; // 1/min clock & lunar refresh in IDLE

function buildInitialData(target) {
  var now = new Date();
  var defaultPower = target === 'CAPSULE' ? 'TRUE_BLACK_OLED' : 'AUTO_ECO';
  var layout = layoutMod.computeLayout(target, 0, defaultPower);
  var hh = now.getHours() < 10 ? '0' + now.getHours() : String(now.getHours());
  var mm = now.getMinutes() < 10 ? '0' + now.getMinutes() : String(now.getMinutes());
  return {
    target: target, phase: 'IDLE', watchStyle: 'MAP_VISUAL', styleLabel: 'Bản đồ',
    rotationDeg: 0, isLandscape: false, powerMode: defaultPower,
    powerLabel: layoutMod.POWER_LABELS[defaultPower] || defaultPower,
    bgColor: layout.bgColor, stageW: layout.width, stageH: layout.height,
    padY: layout.padY, padX: layout.padX,
    mapW: layout.mapW, mapH: layout.mapH, accentColor: '#00E5FF',
    clockText: hh + ':' + mm, lunarLine: lunarMod.formatLunarIdleLine(now),
    distanceText: '--', streetText: 'Chờ lộ trình từ điện thoại',
    maneuverGlyph: '●', maneuverLabel: 'Theo lộ trình', nextManeuverText: '',
    speedKph: 0, speedLimitKph: 0, speedLimitBorder: '#94A3B8',
    zoneBadge: '', etaText: '--', remKmText: '--',
    autoEcoPill: false, linkState: 'IDLE', rainLock: false,
    showBottomBar: false, stepListVisible: false, steps: [],
    mapImageReady: false, mapImageUri: '',
    callVisible: false, callAppName: '', callCaller: '', callBannerPct: 38
  };
}

function setIfChanged(ctx, key, val) {
  if (ctx[key] !== val) ctx[key] = val;
}

function applyViewModel(ctx, vm, tracker) {
  setIfChanged(ctx, 'phase', vm.phase);
  setIfChanged(ctx, 'watchStyle', vm.watchStyle);
  setIfChanged(ctx, 'styleLabel', vm.styleLabel);
  setIfChanged(ctx, 'rotationDeg', vm.rotationDeg);
  setIfChanged(ctx, 'isLandscape', vm.layout.isLandscape);
  setIfChanged(ctx, 'powerMode', vm.powerMode);
  setIfChanged(ctx, 'powerLabel', vm.powerLabel);
  setIfChanged(ctx, 'bgColor', vm.layout.bgColor);
  setIfChanged(ctx, 'stageW', vm.layout.width);
  setIfChanged(ctx, 'stageH', vm.layout.height);
  setIfChanged(ctx, 'padY', vm.layout.padY);
  setIfChanged(ctx, 'padX', vm.layout.padX);
  setIfChanged(ctx, 'mapW', vm.layout.mapW);
  setIfChanged(ctx, 'mapH', vm.layout.mapH);
  setIfChanged(ctx, 'accentColor', vm.accentColor);
  setIfChanged(ctx, 'clockText', vm.clockText);
  setIfChanged(ctx, 'lunarLine', vm.lunarLine);
  setIfChanged(ctx, 'distanceText', vm.distanceText);
  setIfChanged(ctx, 'streetText', vm.streetText);
  setIfChanged(ctx, 'maneuverGlyph', vm.maneuverGlyph);
  setIfChanged(ctx, 'maneuverLabel', vm.maneuverLabel);
  setIfChanged(ctx, 'nextManeuverText', vm.nextManeuverText);
  setIfChanged(ctx, 'speedKph', vm.speedKph);
  setIfChanged(ctx, 'speedLimitKph', vm.speedLimitKph);
  setIfChanged(ctx, 'speedLimitBorder', vm.speedLimitBorder);
  setIfChanged(ctx, 'zoneBadge', vm.zoneBadge);
  setIfChanged(ctx, 'etaText', vm.etaText);
  setIfChanged(ctx, 'remKmText', vm.remKmText);
  setIfChanged(ctx, 'autoEcoPill', vm.autoEcoPill);
  setIfChanged(ctx, 'linkState', vm.linkState);
  setIfChanged(ctx, 'rainLock', vm.rainLock);
  setIfChanged(ctx, 'showBottomBar', vm.showBottomBar);
  setIfChanged(ctx, 'stepListVisible', vm.stepListVisible);
  setIfChanged(ctx, 'mapImageReady', vm.mapImageReady);
  setIfChanged(ctx, 'mapImageUri', vm.mapImageUri);
  setIfChanged(ctx, 'callVisible', vm.callAlert.visible);
  setIfChanged(ctx, 'callAppName', vm.callAlert.appName);
  setIfChanged(ctx, 'callCaller', vm.callAlert.caller);
  setIfChanged(ctx, 'callBannerPct', vm.callAlert.bannerHeightPct);
  if (tracker.lastStepsRev !== vm.stepsRev) {
    tracker.lastStepsRev = vm.stepsRev;
    ctx.steps = vm.steps.slice();
  }
}

function createPageDefinition(opts) {
  var cfg = opts || {};
  var target = String(cfg.target || 'CAPSULE').toUpperCase();
  var platform = cfg.platform || {};
  var deferBoot = Boolean(cfg.deferBoot);
  var timers = cfg.timers || {
    setTimeout: setTimeout, clearTimeout: clearTimeout,
    setInterval: setInterval, clearInterval: clearInterval
  };
  var initial = buildInitialData(target);

  var bridge = null;
  var bootTimerId = null;
  var tickTimerId = null;
  var tickPeriodMs = 0;
  var isVisible = true;
  var tracker = { lastStepsRev: -1 };

  function stopTickTimer() {
    if (tickTimerId !== null) {
      timers.clearInterval(tickTimerId);
      tickTimerId = null;
      tickPeriodMs = 0;
    }
  }

  function syncTickRate(phase) {
    if (!bridge || !isVisible) { stopTickTimer(); return; }
    var desired = phase === 'NAVIGATING' ? COUNTDOWN_TICK_MS : IDLE_TICK_MS;
    if (tickPeriodMs === desired && tickTimerId !== null) return;
    stopTickTimer();
    tickPeriodMs = desired;
    tickTimerId = timers.setInterval(function () {
      if (bridge) bridge.tick(Date.now());
    }, desired);
  }

  return {
    private: Object.assign({}, initial),

    onInit: function () {
      var fresh = buildInitialData(target);
      var keys = Object.keys(fresh);
      for (var i = 0; i < keys.length; i += 1) this[keys[i]] = fresh[keys[i]];
    },

    runDeferredBoot: function () {
      var self = this;
      if (bridge) return;
      bridge = velaBridgeMod.createVelaBridge({
        target: target, platform: platform, timers: timers,
        onViewUpdate: function (vm) {
          applyViewModel(self, vm, tracker);
          syncTickRate(vm.phase);
        }
      });
      bridge.start();
      var vm = bridge.getViewModel();
      applyViewModel(self, vm, tracker);
      syncTickRate(vm.phase);
    },

    onReady: function () {
      var self = this;
      if (deferBoot || bridge || bootTimerId !== null) return;
      bootTimerId = timers.setTimeout(function () {
        bootTimerId = null;
        self.runDeferredBoot();
      }, BOOT_DEFER_MS);
    },

    onShow: function () {
      isVisible = true;
      if (bridge) {
        bridge.tick(Date.now());
        syncTickRate(bridge.getViewModel().phase);
      }
    },

    onHide: function () {
      isVisible = false;
      stopTickTimer();
    },

    onDestroy: function () {
      if (bootTimerId !== null) { timers.clearTimeout(bootTimerId); bootTimerId = null; }
      stopTickTimer();
      if (bridge) { bridge.stop(); bridge = null; }
    },

    getTickPeriodMs: function () { return tickPeriodMs; },
    onCycleStyle: function () { if (bridge) { bridge.state.cycleWatchStyle(Date.now()); applyViewModel(this, bridge.getViewModel(), tracker); } },
    onToggleStepList: function () { if (bridge) { bridge.state.toggleStepList(); applyViewModel(this, bridge.getViewModel(), tracker); } },
    onRotateScreen: function () { if (bridge) { bridge.state.rotateNext(); applyViewModel(this, bridge.getViewModel(), tracker); } },
    onCyclePowerMode: function () { if (bridge) { bridge.state.cyclePowerMode(); applyViewModel(this, bridge.getViewModel(), tracker); } },
    onToggleRainLock: function () { if (bridge) { bridge.state.setRainLock(!this.rainLock); applyViewModel(this, bridge.getViewModel(), tracker); } },
    onMuteCall: function () { if (bridge) { bridge.state.muteCallAlert(); applyViewModel(this, bridge.getViewModel(), tracker); } },
    onReportSpeedCam: function () { if (bridge) bridge.state.reportSpeedCam(); },
    onStopNav: function () { if (bridge) { bridge.state.stopNav(); var vm = bridge.getViewModel(); applyViewModel(this, vm, tracker); syncTickRate(vm.phase); } },
    onMapImgError: function () { if (bridge) { bridge.state.onMapImageError(Date.now()); applyViewModel(this, bridge.getViewModel(), tracker); } }
  };
}

module.exports = {
  BOOT_DEFER_MS: BOOT_DEFER_MS,
  COUNTDOWN_TICK_MS: COUNTDOWN_TICK_MS,
  IDLE_TICK_MS: IDLE_TICK_MS,
  createPageDefinition: createPageDefinition
};
