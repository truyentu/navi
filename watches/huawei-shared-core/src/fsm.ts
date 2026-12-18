// Zero-SDK Pure RAM Trip FSM & 1 Hz Vector pipeline (ArkTS strict & ES5.1 compatible).
import {
  CallAlertFrame, DEFAULT_BASE64_MAX_CHARS, NavTelemetryFrame, UwpFrame, VectorPolylineFrame,
  decodeBase64Frame, encodeBase64Wrap, encodeWatchEvent
} from './uwp';
import {
  POWER_MODES, ProjectedVectorScene, ROTATIONS_DEG, SafeLayout, WATCH_STYLES,
  WatchArchetype, computeSafeLayout, getSpeedLimitBorderColor, getStateAccentColor,
  projectVectorFrameToCanvas
} from './safe_area';
import { createHapticScheduler } from './haptic';
import { formatLunarIdleLine } from './lunar';
import { LinkState, createCountdownWatchdog } from './countdown';
import {
  CALL_BANNER_PCT, CallBannerView, DROUGHT_MS, FrameResult, LONG_STRAIGHT_FREEZE_M, NavSnapshot,
  ScreenPolicy, StepItem, TickResult, TripPhase, WatchFsmOptions, WatchViewModel,
  buildNavSnapshot, callAppName, clampInt, cloneCallAlert, emptyCallAlert, emptyNav, emptyScene,
  formatDist, formatVnClock, upsertStep
} from './fsm_helpers';

export type {
  CallBannerView, FrameResult, LinkState, ScreenPolicy, StepItem, TickResult, TripPhase,
  WatchFsmOptions, WatchViewModel
};

export interface WatchFsm {
  handleFrame: (frame: UwpFrame, nowMs: number) => FrameResult;
  handleBase64Message: (b64: string, nowMs: number) => FrameResult;
  tick: (nowMs: number) => TickResult;
  cycleWatchStyle: (nowMs: number) => void;
  rotateNext: () => void;
  cyclePowerMode: () => void;
  setRainLock: (locked: boolean) => void;
  toggleStepList: () => void;
  muteCallAlert: () => void;
  reportSpeedCam: () => void;
  stopNav: () => void;
  detachWatch: () => void;
  resyncTrip: () => void;
  enterIdle: () => void;
  destroy: () => void;
  getViewModel: () => WatchViewModel;
}

export function createWatchFsm(opts?: WatchFsmOptions): WatchFsm {
  const cfg: WatchFsmOptions = opts || {};
  const archetype: WatchArchetype = cfg.archetype === 'ROUND' ? 'ROUND' : 'RECT';
  const screenW = typeof cfg.screenW === 'number' ? cfg.screenW : (archetype === 'ROUND' ? 466 : 408);
  const screenH = typeof cfg.screenH === 'number' ? cfg.screenH : (archetype === 'ROUND' ? 466 : 480);
  const cornerRadiusPx = typeof cfg.cornerRadiusPx === 'number' ? cfg.cornerRadiusPx : (archetype === 'ROUND' ? 233 : 68);
  const maxVectorPts = clampInt(cfg.maxVectorPts, 45, 0, 90);
  const batPct = clampInt(cfg.batteryPct, 85, 0, 100);
  const rssiNeg = clampInt(cfg.rssiNeg, 60, 0, 255);
  const hap = createHapticScheduler({ vibrateFn: cfg.vibrateFn, timers: cfg.timers });
  const cw = createCountdownWatchdog();

  let seq = 0;
  let phase: TripPhase = 'IDLE';
  let tripId = -1;
  let styleIdx = 0;
  let rotIdx = 0;
  let powerIdx = 1;
  let rainLock = false;
  let stepListVisible = false;
  let watchDetached = false;
  let lastVectorAtMs = -1;
  let vectorReqAtMs = -1;
  let droughtReported = false;
  let mutedCallId = -1;
  let rawVector: VectorPolylineFrame | null = null;
  let vectorScene: ProjectedVectorScene = emptyScene();
  let nav: NavSnapshot = emptyNav();
  let steps: StepItem[] = [];
  let stepsRev = 0;
  let callAlert: CallBannerView = emptyCallAlert();
  const initMs = typeof cfg.nowMs === 'number' ? cfg.nowMs : Date.now();
  let clockText = formatVnClock(initMs);
  let lunarLine = formatLunarIdleLine(initMs);

  function nextSeq(): number {
    seq = (seq + 1) & 0xFF;
    return seq;
  }

  function currentLayout(): SafeLayout {
    return computeSafeLayout(archetype, screenW, screenH, cornerRadiusPx, ROTATIONS_DEG[rotIdx], POWER_MODES[powerIdx]);
  }

  function screenPolicy(): ScreenPolicy {
    const mode = POWER_MODES[powerIdx];
    if (phase !== 'NAVIGATING') return { keepScreenOn: false, dimmed: false, powerMode: mode };
    const keepOn = nav.wakeScreenNow || mode === 'ALWAYS_ON' || mode === 'AUTO_ECO';
    return { keepScreenOn: keepOn, dimmed: !nav.wakeScreenNow && mode === 'DIM_SLEEP', powerMode: mode };
  }

  function notifyPolicy(): void {
    if (cfg.onScreenPolicyChange) cfg.onScreenPolicyChange(screenPolicy());
  }

  function emitEvent(eventType: number, p1: number, p2: number): void {
    const bytes = encodeWatchEvent({
      seq: nextSeq(), flags: 0, tripId: tripId >= 0 ? tripId : 0, eventType: eventType,
      param1: p1, param2: p2, watchBatPct: batPct, rssiNeg: rssiNeg
    });
    if (cfg.onWatchEventBytes) cfg.onWatchEventBytes(bytes);
    if (cfg.onWatchEventBase64) cfg.onWatchEventBase64(encodeBase64Wrap(bytes, DEFAULT_BASE64_MAX_CHARS));
  }

  function reprojectVector(): void {
    vectorScene = rawVector ? projectVectorFrameToCanvas(rawVector, currentLayout().canvasBox, maxVectorPts) : emptyScene();
  }

  function resetDrought(nowMs: number): void {
    vectorReqAtMs = nowMs;
    lastVectorAtMs = -1;
    droughtReported = false;
  }

  function enterIdle(): void {
    phase = 'IDLE';
    tripId = -1;
    watchDetached = false;
    stepListVisible = false;
    nav = emptyNav();
    steps = [];
    stepsRev += 1;
    cw.reset();
    rawVector = null;
    vectorScene = emptyScene();
    lastVectorAtMs = -1;
    vectorReqAtMs = -1;
    droughtReported = false;
    notifyPolicy();
  }

  function handleNav02(f: NavTelemetryFrame, nowMs: number): void {
    cw.markPacket(nowMs);
    if (!f.stateFlags.navActive && !f.stateFlags.arrived) { enterIdle(); return; }
    const prevEco = nav.ecoFrozen;
    if (tripId !== f.tripId) {
      tripId = f.tripId;
      steps = [];
      stepsRev += 1;
      watchDetached = false;
      rawVector = null;
      vectorScene = emptyScene();
      resetDrought(nowMs);
    }
    const eco = f.zones.ecoHudMode || f.maneuverDistM > LONG_STRAIGHT_FREEZE_M;
    phase = f.stateFlags.arrived ? 'ARRIVED' : 'NAVIGATING';
    nav = buildNavSnapshot(f, eco);
    const freeze = !f.stateFlags.navActive || f.stateFlags.arrived || f.stateFlags.offRoute ||
      f.stateFlags.inTunnel || f.stateFlags.gpsWeak;
    cw.anchor(f.maneuverDistM, f.speedKphX10, nowMs, freeze);
    if (upsertStep(steps, f.maneuverId, f.maneuverDistM, f.streetUtf8)) stepsRev += 1;
    if (WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && !eco) {
      if (prevEco) resetDrought(nowMs);
      else if (vectorReqAtMs < 0) vectorReqAtMs = nowMs;
    }
    notifyPolicy();
    if (f.hapticCode > 0) hap.trigger(f.hapticCode, nowMs);
  }

  function handleCall06(f: CallAlertFrame, nowMs: number): void {
    cw.markPacket(nowMs);
    if (f.callFlags.callEndedOrAnswered) {
      if (callAlert.visible && f.callId === callAlert.callId) {
        callAlert.visible = false;
        hap.stopCallLoop();
      }
      if (f.callId === mutedCallId) mutedCallId = -1;
      return;
    }
    callAlert = {
      visible: true, callId: f.callId, appId: f.appId, appName: callAppName(f.appId),
      caller: f.callerUtf8, isVideo: f.callFlags.isVideoCall, bannerHeightPct: CALL_BANNER_PCT
    };
    if (f.callFlags.ringingLoop && f.callId !== mutedCallId) hap.trigger(10, nowMs);
  }

  function handleFrame(frame: UwpFrame, nowMs: number): FrameResult {
    if (frame.msgType === 0x01) { cw.markPacket(nowMs); return { ok: true, msgType: 0x01 }; }
    if (frame.msgType === 0x02) { handleNav02(frame, nowMs); return { ok: true, msgType: 0x02 }; }
    if (frame.msgType === 0x03) {
      if (phase !== 'IDLE') {
        cw.markPacket(nowMs);
        rawVector = frame;
        lastVectorAtMs = nowMs;
        vectorReqAtMs = nowMs;
        droughtReported = false;
        reprojectVector();
      }
      return { ok: true, msgType: 0x03 };
    }
    if (frame.msgType === 0x04) return { ok: true, msgType: 0x04 };
    if (frame.msgType === 0x06) { handleCall06(frame, nowMs); return { ok: true, msgType: 0x06 }; }
    return { ok: false, msgType: frame.msgType };
  }

  function tick(nowMs: number): TickResult {
    clockText = formatVnClock(nowMs);
    if (phase === 'IDLE') lunarLine = formatLunarIdleLine(nowMs);
    const isNav = phase === 'NAVIGATING';
    const stepRes = cw.step(nowMs, isNav);
    if (stepRes.triggerLinkLost) hap.trigger(9, nowMs);
    let droughtTriggered = false;
    if (isNav && WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && !nav.ecoFrozen && !droughtReported) {
      let baseTs = lastVectorAtMs >= 0 ? lastVectorAtMs : vectorReqAtMs;
      if (baseTs < 0 || nowMs < baseTs) {
        vectorReqAtMs = nowMs;
        if (lastVectorAtMs >= 0) lastVectorAtMs = nowMs;
        baseTs = nowMs;
      }
      if (nowMs - baseTs > DROUGHT_MS) {
        droughtReported = true;
        droughtTriggered = true;
        styleIdx = 1;
        emitEvent(19, Math.min(65535, nowMs - baseTs), 1);
      }
    }
    return { displayDistM: stepRes.displayDistM, linkState: stepRes.linkState, droughtTriggered: droughtTriggered };
  }

  return {
    handleFrame: handleFrame,
    handleBase64Message: (b64: string, nowMs: number): FrameResult => {
      try { return handleFrame(decodeBase64Frame(b64, DEFAULT_BASE64_MAX_CHARS), nowMs); }
      catch (err) { return { ok: false, error: err instanceof Error ? err.message : 'decode_error' }; }
    },
    tick: tick,
    cycleWatchStyle: (nowMs: number): void => {
      styleIdx = (styleIdx + 1) % WATCH_STYLES.length;
      if (WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && phase === 'NAVIGATING' && !nav.ecoFrozen) resetDrought(nowMs);
      emitEvent(18, styleIdx, 0);
    },
    rotateNext: (): void => { rotIdx = (rotIdx + 1) % ROTATIONS_DEG.length; reprojectVector(); },
    cyclePowerMode: (): void => { powerIdx = (powerIdx + 1) % POWER_MODES.length; notifyPolicy(); },
    setRainLock: (locked: boolean): void => { rainLock = locked; if (rainLock) stepListVisible = false; },
    toggleStepList: (): void => { if (!rainLock) stepListVisible = !stepListVisible; },
    muteCallAlert: (): void => {
      if (callAlert.visible) {
        mutedCallId = callAlert.callId;
        hap.stopCallLoop();
        emitEvent(17, callAlert.callId, 0);
      }
    },
    reportSpeedCam: (): void => { emitEvent(1, 0, 0); },
    stopNav: (): void => { emitEvent(8, 0, 0); enterIdle(); },
    detachWatch: (): void => { watchDetached = true; emitEvent(9, 0, 0); },
    resyncTrip: (): void => { watchDetached = false; emitEvent(10, 0, 0); },
    enterIdle: enterIdle,
    destroy: (): void => { callAlert.visible = false; mutedCallId = -1; hap.cancelAll(); enterIdle(); },
    getViewModel: (): WatchViewModel => {
      const dist = phase === 'NAVIGATING' ? cw.getDisplayDistM() : nav.maneuverDistM;
      return {
        phase: phase, tripId: tripId >= 0 ? tripId : 0, watchStyle: WATCH_STYLES[styleIdx],
        rotationDeg: ROTATIONS_DEG[rotIdx], powerMode: POWER_MODES[powerIdx], layout: currentLayout(),
        screenPolicy: screenPolicy(), clockText: clockText, lunarLine: lunarLine,
        distanceText: formatDist(dist), displayDistM: dist, streetText: nav.streetUtf8,
        maneuverId: nav.maneuverId, nextManeuverId: nav.nextManeuverId, roundaboutExit: nav.roundaboutExit,
        speedKph: nav.speedKph, speedLimitKph: nav.speedLimitKph,
        speedLimitBorder: getSpeedLimitBorderColor(nav.speedLimitVerified),
        accentColor: getStateAccentColor(nav.speedExceeded, nav.offRoute, dist),
        camType: nav.camType, camDistM: nav.camDistM, zoneFlags: nav.zoneFlags,
        etaText: nav.etaMin > 0 ? String(nav.etaMin) + 'p' : '--',
        remKmText: nav.totalRemHm > 0 ? (nav.totalRemHm / 10).toFixed(1) + ' km' : '--',
        autoEcoPill: nav.ecoFrozen, linkState: cw.getLinkState(), watchDetached: watchDetached,
        rainLock: rainLock, showBottomBar: !rainLock && phase !== 'IDLE',
        stepListVisible: !rainLock && stepListVisible, steps: steps.slice(), stepsRev: stepsRev,
        hasVectorScene: rawVector !== null, vectorScene: vectorScene, callAlert: cloneCallAlert(callAlert)
      };
    }
  };
}
