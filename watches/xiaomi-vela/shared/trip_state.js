'use strict';
// Pure RAM Trip FSM for Xiaomi Vela (Band 9 CAPSULE & Band 9 Pro BANDPRO).
// Cold start always begins in IDLE (< 50 ms, 0 PNG decode).

var decoder = require('./uwp_decoder.js');
var doubleBuffer = require('./double_buffer.js');
var countdownMod = require('./countdown.js');
var hapticMod = require('./haptic_emul.js');
var lunarMod = require('./lunar.js');
var layoutMod = require('./layout_tokens.js');

var LONG_STRAIGHT_FREEZE_M = 800;
var MAX_STEP_HISTORY = 6;
var CALL_BANNER_HEIGHT_PCT = 38; // Within 35-40% spec

function pad2(n) { return n < 10 ? '0' + n : String(n); }
function formatClock(d) { return pad2(d.getHours()) + ':' + pad2(d.getMinutes()); }

function createTripState(opts) {
  var cfg = opts || {};
  var target = String(cfg.target || 'CAPSULE').toUpperCase();
  var onWatchEvent = typeof cfg.onWatchEvent === 'function' ? cfg.onWatchEvent : null;
  var onScreenPolicyChange = typeof cfg.onScreenPolicyChange === 'function' ? cfg.onScreenPolicyChange : null;
  var onAsyncUpdate = typeof cfg.onAsyncUpdate === 'function' ? cfg.onAsyncUpdate : null;
  var nextSeqFn = typeof cfg.nextSeq === 'function' ? cfg.nextSeq : null;

  var db = cfg.doubleBuffer || doubleBuffer.createDoubleBuffer({
    target: target, fileAdapter: cfg.fileAdapter || null
  });
  var cd = countdownMod.createCountdown({ tickIntervalMs: 200 });
  var wd = countdownMod.createWatchdog({ staleMs: 5000, lostMs: 10000 });
  var hap = cfg.haptic || hapticMod.createHapticEmulator({ vibrator: cfg.vibrator || null, timers: cfg.timers || null });

  var localSeq = 0;
  var phase = 'IDLE';
  var tripId = 0;
  var styleIdx = 0;
  var rotIdx = 0;
  var powerIdx = target === 'CAPSULE' ? 3 : 1; // Band 9: TRUE_BLACK_OLED, Band 9 Pro: AUTO_ECO
  var rainLock = false;
  var stepListVisible = false;
  var watchDetached = false;
  var batteryPct = typeof cfg.batteryPct === 'number' ? cfg.batteryPct : 85;
  var rssiNeg = typeof cfg.rssiNeg === 'number' ? cfg.rssiNeg : 60;
  var nav = {
    speedKph: 0, speedLimitKph: 0, speedLimitVerified: false,
    camType: 0, camDistM: 0, maneuverId: 0, nextManeuverId: 0, roundaboutExit: 0,
    maneuverDistM: 0, etaMin: 0, totalRemHm: 0, headingDeg: 0, zoneFlags: 0,
    streetUtf8: '', ecoFrozen: false,
    stateFlags: {
      navActive: false, offRoute: false, inTunnel: false, arrived: false,
      speedExceeded: false, wakeScreenNow: false, gpsWeak: false, speedLimitVerified: false
    }
  };
  var steps = [];
  var stepsRev = 0;
  var callAlert = {
    visible: false, callId: 0, appId: 0, appName: '', caller: '',
    isVideo: false, bannerHeightPct: CALL_BANNER_HEIGHT_PCT
  };
  var nowDate = cfg.nowMs ? new Date(cfg.nowMs) : new Date();
  var lunarLine = lunarMod.formatLunarIdleLine(nowDate);
  var clockText = formatClock(nowDate);

  function nextSeq() {
    if (nextSeqFn) return nextSeqFn();
    localSeq = (localSeq + 1) & 0xFF;
    return localSeq;
  }

  function computeScreenPolicy() {
    var mode = layoutMod.POWER_MODES[powerIdx];
    if (phase !== 'NAVIGATING') {
      return { keepScreenOn: false, dimmed: false, powerMode: mode };
    }
    var wake = Boolean(nav.stateFlags && nav.stateFlags.wakeScreenNow);
    var keepOn = wake || mode === 'ALWAYS_ON' || mode === 'AUTO_ECO';
    var dimmed = !wake && mode === 'DIM_SLEEP';
    return { keepScreenOn: keepOn, dimmed: dimmed, powerMode: mode };
  }

  function notifyScreenPolicy() {
    if (onScreenPolicyChange) onScreenPolicyChange(computeScreenPolicy());
  }

  function emitWatchEvent(eventType, param1, param2) {
    if (!onWatchEvent) return null;
    var raw = decoder.encodeWatchEvent({
      seq: nextSeq(), flags: 0, tripId: tripId, eventType: eventType,
      param1: param1 || 0, param2: param2 || 0, watchBatPct: batteryPct, rssiNeg: rssiNeg
    });
    onWatchEvent(raw);
    return raw;
  }

  function recordStep(maneuverId, distM, street) {
    if (!street) return;
    var head = steps[0];
    if (head && head.street === street && head.maneuverId === maneuverId) {
      if (head.distM !== distM) { head.distM = distM; stepsRev += 1; }
      return;
    }
    steps.unshift({ maneuverId: maneuverId, distM: distM, street: street });
    if (steps.length > MAX_STEP_HISTORY) steps.pop();
    stepsRev += 1;
  }

  function enterIdle() {
    phase = 'IDLE';
    tripId = 0;
    watchDetached = false;
    stepListVisible = false;
    nav.ecoFrozen = false;
    nav.stateFlags.navActive = false;
    nav.stateFlags.wakeScreenNow = false;
    cd.reset();
    wd.reset();
    db.resetTrip();
    notifyScreenPolicy();
  }

  function triggerMapFallback(nowMs, reasonCode) {
    if (layoutMod.WATCH_STYLES[styleIdx] === 'MAP_VISUAL') styleIdx = 1; // ARROW_MINIMAL
    var info = db.reportRenderError(nowMs);
    emitWatchEvent(19, Math.min(65535, info.droughtMs), reasonCode || info.reasonCode);
  }

  function handleNav02(f, nowMs) {
    wd.markPacket(nowMs);
    if (!f.stateFlags.navActive && !f.stateFlags.arrived) {
      enterIdle();
      return;
    }
    var prevEcoFrozen = nav.ecoFrozen;
    if (tripId !== f.tripId) {
      tripId = f.tripId;
      steps = [];
      stepsRev += 1;
      db.resetTrip();
      watchDetached = false;
    }
    var ecoFrozen = Boolean(f.zones && f.zones.ecoHudMode) || f.maneuverDistM > LONG_STRAIGHT_FREEZE_M;
    phase = f.stateFlags.arrived ? 'ARRIVED' : 'NAVIGATING';
    nav = {
      speedKph: Math.round(f.speedKphX10 / 10),
      speedLimitKph: f.speedLimitKph,
      speedLimitVerified: Boolean(f.stateFlags.speedLimitVerified),
      camType: f.camType, camDistM: f.camDistM,
      maneuverId: f.maneuverId, nextManeuverId: f.nextManeuverId, roundaboutExit: f.roundaboutExit,
      maneuverDistM: f.maneuverDistM, etaMin: f.etaMin, totalRemHm: f.totalRemHm,
      headingDeg: f.headingDeg, zoneFlags: f.zoneFlags, streetUtf8: f.streetUtf8,
      ecoFrozen: ecoFrozen, stateFlags: f.stateFlags
    };
    cd.anchor(f.maneuverDistM, f.speedKphX10, nowMs, f.stateFlags);
    recordStep(f.maneuverId, f.maneuverDistM, f.streetUtf8);
    if (layoutMod.WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && !ecoFrozen) {
      if (prevEcoFrozen) db.resetDroughtWindow(nowMs);
      else db.markMapRequested(nowMs);
    }
    notifyScreenPolicy();
    if (f.hapticCode > 0) hap.trigger(f.hapticCode, nowMs);
  }

  function handleBitmap04(f, nowMs) {
    if (phase === 'IDLE' || tripId <= 0) return { status: 'dropped_stale_trip', bitmapId: f.bitmapId };
    wd.markPacket(nowMs);
    return db.ingestChunk(f, nowMs, tripId, function (res) {
      if (res.status === 'swapped') {
        emitWatchEvent(6, res.bitmapId, 0); // AckBitmapChunk only AFTER write success
      } else if (res.status === 'write_failed') {
        triggerMapFallback(nowMs, res.reasonCode || 2);
      }
      if (onAsyncUpdate) onAsyncUpdate(getViewModel());
    });
  }

  function handleCall06(f, nowMs) {
    wd.markPacket(nowMs);
    if (f.callFlags.callEndedOrAnswered) {
      callAlert.visible = false;
      hap.stopCallLoop();
      return;
    }
    callAlert = {
      visible: true, callId: f.callId, appId: f.appId,
      appName: layoutMod.CALL_APPS[f.appId] || 'Cuộc gọi',
      caller: f.callerUtf8, isVideo: Boolean(f.callFlags.isVideoCall),
      bannerHeightPct: CALL_BANNER_HEIGHT_PCT
    };
    if (f.callFlags.ringingLoop) hap.trigger(10, nowMs);
  }

  function handleDecodedFrame(frame, nowMs) {
    var ts = typeof nowMs === 'number' ? nowMs : Date.now();
    if (frame.msgType === 0x01) { wd.markPacket(ts); return { ok: true, msgType: 0x01 }; }
    if (frame.msgType === 0x02) { handleNav02(frame, ts); return { ok: true, msgType: 0x02 }; }
    if (frame.msgType === 0x03) { wd.markPacket(ts); return { ok: true, msgType: 0x03 }; }
    if (frame.msgType === 0x04) { return handleBitmap04(frame, ts); }
    if (frame.msgType === 0x06) { handleCall06(frame, ts); return { ok: true, msgType: 0x06 }; }
    return { ok: false, msgType: frame.msgType };
  }

  function tick(nowMs) {
    var ts = typeof nowMs === 'number' ? nowMs : Date.now();
    var d = new Date(ts);
    clockText = formatClock(d);
    if (phase === 'IDLE') lunarLine = lunarMod.formatLunarIdleLine(d);

    var isNav = phase === 'NAVIGATING';
    var wdRes = wd.evaluate(ts, isNav);
    if (wdRes.triggerHapticCode === 9) hap.trigger(9, ts);

    var cdRes = cd.step(ts, wdRes.linkState !== 'OK');
    var isMapStyle = layoutMod.WATCH_STYLES[styleIdx] === 'MAP_VISUAL';
    var drought = db.checkDrought(ts, isNav && isMapStyle, nav.ecoFrozen);
    if (drought) {
      styleIdx = 1; // Anti-Black-Screen -> ARROW_MINIMAL
      emitWatchEvent(19, Math.min(65535, drought.droughtMs), drought.reasonCode);
    }
    return { displayDistM: cdRes.displayDistM, linkState: wdRes.linkState, drought: drought };
  }

  function cycleWatchStyle(nowMs) {
    styleIdx = (styleIdx + 1) % layoutMod.WATCH_STYLES.length;
    if (layoutMod.WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && phase === 'NAVIGATING' && !nav.ecoFrozen) {
      db.resetDroughtWindow(typeof nowMs === 'number' ? nowMs : Date.now());
    }
    emitWatchEvent(18, styleIdx, 0);
  }

  function rotateNext() { rotIdx = (rotIdx + 1) % layoutMod.ROTATIONS.length; }
  function cyclePowerMode() { powerIdx = (powerIdx + 1) % layoutMod.POWER_MODES.length; notifyScreenPolicy(); }
  function setRainLock(locked) { rainLock = Boolean(locked); if (rainLock) stepListVisible = false; }
  function toggleStepList() { if (!rainLock) stepListVisible = !stepListVisible; }

  function muteCallAlert() {
    if (!callAlert.visible) return;
    hap.stopCallLoop();
    emitWatchEvent(17, callAlert.callId, 0);
  }

  function reportSpeedCam() { emitWatchEvent(1, 0, 0); }
  function stopNav() { emitWatchEvent(8, 0, 0); enterIdle(); }
  function detachWatch() { watchDetached = true; emitWatchEvent(9, 0, 0); }
  function resyncTrip() { watchDetached = false; emitWatchEvent(10, 0, 0); }
  function onMapImageError(nowMs) { triggerMapFallback(typeof nowMs === 'number' ? nowMs : Date.now(), 2); }

  function getViewModel() {
    var watchStyle = layoutMod.WATCH_STYLES[styleIdx];
    var rotationDeg = layoutMod.ROTATIONS[rotIdx];
    var powerMode = layoutMod.POWER_MODES[powerIdx];
    var displayDistM = phase === 'NAVIGATING' ? cd.getDisplayDistM() : nav.maneuverDistM;
    var mv = layoutMod.getManeuverVisual(nav.maneuverId, nav.roundaboutExit);
    var nextMv = layoutMod.getManeuverVisual(nav.nextManeuverId, 0);
    return {
      target: target, phase: phase, tripId: tripId, watchStyle: watchStyle,
      styleLabel: layoutMod.STYLE_LABELS[watchStyle] || watchStyle,
      rotationDeg: rotationDeg, powerMode: powerMode,
      powerLabel: layoutMod.POWER_LABELS[powerMode] || powerMode,
      layout: layoutMod.computeLayout(target, rotationDeg, powerMode),
      screenPolicy: computeScreenPolicy(), clockText: clockText, lunarLine: lunarLine,
      distanceText: layoutMod.formatDistanceText(displayDistM), displayDistM: displayDistM,
      streetText: nav.streetUtf8, maneuverGlyph: mv.glyph, maneuverLabel: mv.label,
      nextManeuverText: nav.nextManeuverId > 0 ? 'Tiếp: ' + nextMv.glyph + ' ' + nextMv.label : '',
      speedKph: nav.speedKph, speedLimitKph: nav.speedLimitKph,
      speedLimitBorder: layoutMod.getSpeedLimitBorderColor(nav.speedLimitVerified),
      accentColor: layoutMod.getStateAccentColor(nav.stateFlags, displayDistM),
      maneuverIcon: layoutMod.getManeuverIconFile(nav.maneuverId),
      nextManeuverIcon: layoutMod.getManeuverIconFile(nav.nextManeuverId),
      alertIcon: layoutMod.getAlertIconFile(nav.camType, nav.zoneFlags),
      zoneBadge: layoutMod.getZoneBadgeText(nav.camType, nav.camDistM, nav.zoneFlags),
      etaText: nav.etaMin > 0 ? nav.etaMin + 'p' : '--',
      remKmText: nav.totalRemHm > 0 ? (nav.totalRemHm / 10).toFixed(1) + ' km' : '--',
      autoEcoPill: nav.ecoFrozen, linkState: wd.getLinkState(), watchDetached: watchDetached,
      rainLock: rainLock, showBottomBar: !rainLock && phase !== 'IDLE',
      stepListVisible: !rainLock && stepListVisible, steps: steps, stepsRev: stepsRev,
      mapImageReady: db.hasValidFrame(), mapImageUri: db.getActiveUri(),
      callAlert: Object.assign({}, callAlert)
    };
  }

  return {
    handleDecodedFrame: handleDecodedFrame, tick: tick,
    cycleWatchStyle: cycleWatchStyle, rotateNext: rotateNext, cyclePowerMode: cyclePowerMode,
    setRainLock: setRainLock, toggleStepList: toggleStepList, muteCallAlert: muteCallAlert,
    reportSpeedCam: reportSpeedCam, stopNav: stopNav, detachWatch: detachWatch, resyncTrip: resyncTrip,
    onMapImageError: onMapImageError, enterIdle: enterIdle,
    destroy: function () { hap.cancelAll(); },
    getViewModel: getViewModel
  };
}

module.exports = {
  LONG_STRAIGHT_FREEZE_M: LONG_STRAIGHT_FREEZE_M,
  CALL_BANNER_HEIGHT_PCT: CALL_BANNER_HEIGHT_PCT,
  createTripState: createTripState
};
