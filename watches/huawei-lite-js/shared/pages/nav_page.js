'use strict';
// Single-codebase Huawei Lite Wearable FA Model page controller (ES5.1).
// Shared by entry-rect (Watch Fit 5 408*480) & entry-round (466*466).
// Safe-Boot: onInit() runs pure RAM init < 50 ms; P2pClient registers via setTimeout(200).
// Canvas: renders <= 1 Hz (< 20 KB scratch); text countdown runs 4 Hz (250 ms) in NAV only.

var bootMod = require('../boot.js');
var bridgeMod = require('../p2p_bridge.js');
var canvasMod = require('../canvas_renderer.js');
var binder = require('./vm_binder.js');

var NAV_TICK_MS = 250; // 4 Hz text countdown (>= 200 ms gate floor)
var IDLE_TICK_MS = 60000; // 1/min clock & lunar refresh in IDLE
var DOM_PAINT_DELAY_MS = 32; // One-shot deferred paint after canvas mount/resize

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
  var pendingPaintTimerId = null;
  var tickPeriodMs = 0;
  var isVisible = true;
  var tracker = { lastStepsRev: -1, prevShowCanvas: false, prevCanvasW: 0, prevCanvasH: 0 };
  var initial = binder.buildInitialData(archetype, screenW, screenH, cornerRadiusPx, nowFn());

  function clearPendingPaint() {
    if (pendingPaintTimerId !== null) {
      timers.clearTimeout(pendingPaintTimerId);
      pendingPaintTimerId = null;
    }
  }

  function stopTickTimer() {
    if (tickTimerId !== null) {
      timers.clearInterval(tickTimerId);
      tickTimerId = null;
      tickPeriodMs = 0;
    }
  }

  function paintCanvas(pageCtx, vm, ts, force) {
    var mounted = Boolean(pageCtx.showCanvas);
    var resized = mounted && (tracker.prevCanvasW !== pageCtx.canvasW || tracker.prevCanvasH !== pageCtx.canvasH);
    var newlyShown = mounted && !tracker.prevShowCanvas;
    tracker.prevShowCanvas = mounted;
    tracker.prevCanvasW = pageCtx.canvasW;
    tracker.prevCanvasH = pageCtx.canvasH;
    if (!mounted) { clearPendingPaint(); return; }

    var hasRef = Boolean(pageCtx.$refs && pageCtx.$refs.navCanvas &&
      typeof pageCtx.$refs.navCanvas.getContext === 'function');
    if (hasRef) {
      try {
        var c2d = pageCtx.$refs.navCanvas.getContext('2d');
        renderer.render(c2d, vm, ts, Boolean(force || resized), { w: pageCtx.canvasW, h: pageCtx.canvasH });
      } catch (_e) {}
    } else if ((newlyShown || resized) && pendingPaintTimerId === null) {
      pendingPaintTimerId = timers.setTimeout(function () {
        pendingPaintTimerId = null;
        if (!bridge || !isVisible || !pageCtx.showCanvas) return;
        paintCanvas(pageCtx, bridge.getViewModel(), nowFn(), true);
      }, DOM_PAINT_DELAY_MS);
    }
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

  function syncUi(pageCtx, vm, ts, forceCanvas) {
    binder.applyViewModel(pageCtx, vm, screenW, screenH, tracker);
    syncTickRate(pageCtx, vm.phase);
    paintCanvas(pageCtx, vm, ts, forceCanvas);
  }

  function resetRuntimeState() {
    clearPendingPaint();
    stopTickTimer();
    isVisible = true;
    tracker.lastStepsRev = -1;
    tracker.prevShowCanvas = false;
    tracker.prevCanvasW = 0;
    tracker.prevCanvasH = 0;
    renderer.resetThrottle();
  }

  return {
    data: binder.copyPlainFields(initial),

    onInit: function () {
      resetRuntimeState();
      var fresh = binder.buildInitialData(archetype, screenW, screenH, cornerRadiusPx, nowFn());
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
          if (!ok) binder.setIfChanged(self, 'bootStatusText', 'Chưa kết nối Huawei Health');
          if (bootCtrl) bootCtrl.markReady(ok ? 'p2p_registered' : 'p2p_failed');
        },
        onViewUpdate: function (vm, eventTs) {
          if (bootCtrl && vm.phase !== 'IDLE') bootCtrl.markReady('frame_received');
          syncUi(self, vm, typeof eventTs === 'number' ? eventTs : nowFn(), false);
        }
      });
      bridge.start();
      syncUi(self, bridge.getViewModel(), nowFn(), false);
    },

    onReady: function () {
      var self = this;
      if (bootCtrl) return;
      bootCtrl = bootMod.createSafeBootController({
        timers: timers,
        onRegisterP2p: function () { self.runDeferredBoot(); },
        onSplashStateChange: function (visible) {
          binder.setIfChanged(self, 'bootSplashVisible', visible);
          binder.syncSplashFlags(self);
        },
        onBootError: function () { binder.setIfChanged(self, 'bootStatusText', 'Chế độ chờ offline'); }
      });
      bootCtrl.schedule();
    },

    onShow: function () {
      isVisible = true;
      if (bridge) this.runTick(nowFn());
    },

    onHide: function () {
      isVisible = false;
      clearPendingPaint();
      stopTickTimer();
    },

    onBackPress: function () {
      if (this.stepListVisible && bridge) {
        bridge.fsm.toggleStepList();
        syncUi(this, bridge.getViewModel(), nowFn(), false);
        return true;
      }
      return false;
    },

    onDestroy: function () {
      resetRuntimeState();
      if (bootCtrl) { bootCtrl.destroy(); bootCtrl = null; }
      if (bridge) { bridge.stop(); bridge = null; }
    },

    runTick: function (overrideMs) {
      if (!bridge) return;
      var ts = typeof overrideMs === 'number' ? overrideMs : nowFn();
      bridge.tick(ts);
    },

    getTickPeriodMs: function () { return tickPeriodMs; },
    onCycleStyle: function () { if (bridge && !this.rainLock) { var ts = nowFn(); bridge.fsm.cycleWatchStyle(ts); syncUi(this, bridge.getViewModel(), ts, true); } },
    onToggleStepList: function () { if (bridge) { bridge.fsm.toggleStepList(); syncUi(this, bridge.getViewModel(), nowFn(), false); } },
    onRotateScreen: function () { if (bridge && !this.rainLock) { var ts = nowFn(); bridge.fsm.rotateNext(); syncUi(this, bridge.getViewModel(), ts, true); } },
    onCyclePowerMode: function () { if (bridge && !this.rainLock) { bridge.fsm.cyclePowerMode(); syncUi(this, bridge.getViewModel(), nowFn(), false); } },
    onToggleRainLock: function () { if (bridge) { bridge.fsm.setRainLock(!this.rainLock); syncUi(this, bridge.getViewModel(), nowFn(), false); } },
    onMuteCall: function () { if (bridge) { bridge.fsm.muteCallAlert(); syncUi(this, bridge.getViewModel(), nowFn(), false); } },
    onReportSpeedCam: function () { if (bridge) bridge.fsm.reportSpeedCam(); },
    onStopNav: function () { if (bridge) { bridge.fsm.stopNav(); syncUi(this, bridge.getViewModel(), nowFn(), false); } },
    onWatchDetach: function () { if (bridge) { bridge.fsm.detachWatch(); syncUi(this, bridge.getViewModel(), nowFn(), false); } },
    onResyncTrip: function () { if (bridge) { bridge.fsm.resyncTrip(); syncUi(this, bridge.getViewModel(), nowFn(), false); } },
    onCycleRouteColor: function () { if (bridge && !this.rainLock) { renderer.cycleRouteColor(); syncUi(this, bridge.getViewModel(), nowFn(), true); } },
    onCanvasTap: function () { if (bridge) bridge.triggerTemporaryWake(4000, nowFn()); }
  };
}

module.exports = {
  NAV_TICK_MS: NAV_TICK_MS,
  IDLE_TICK_MS: IDLE_TICK_MS,
  createLiteNavPage: createLiteNavPage
};
