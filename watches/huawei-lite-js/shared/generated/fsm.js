"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.createWatchFsm = createWatchFsm;
var uwp_1 = require("./uwp");
var safe_area_1 = require("./safe_area");
var haptic_1 = require("./haptic");
var lunar_1 = require("./lunar");
var countdown_1 = require("./countdown");
var fsm_helpers_1 = require("./fsm_helpers");
function createWatchFsm(opts) {
    var cfg = opts || {};
    var archetype = cfg.archetype === 'ROUND' ? 'ROUND' : 'RECT';
    var screenW = typeof cfg.screenW === 'number' ? cfg.screenW : (archetype === 'ROUND' ? 466 : 408);
    var screenH = typeof cfg.screenH === 'number' ? cfg.screenH : (archetype === 'ROUND' ? 466 : 480);
    var cornerRadiusPx = typeof cfg.cornerRadiusPx === 'number' ? cfg.cornerRadiusPx : (archetype === 'ROUND' ? 233 : 68);
    var maxVectorPts = (0, fsm_helpers_1.clampInt)(cfg.maxVectorPts, 45, 0, 90);
    var batPct = (0, fsm_helpers_1.clampInt)(cfg.batteryPct, 85, 0, 100);
    var rssiNeg = (0, fsm_helpers_1.clampInt)(cfg.rssiNeg, 60, 0, 255);
    var hap = (0, haptic_1.createHapticScheduler)({ vibrateFn: cfg.vibrateFn, timers: cfg.timers });
    var cw = (0, countdown_1.createCountdownWatchdog)();
    var seq = 0;
    var phase = 'IDLE';
    var tripId = -1;
    var styleIdx = 0;
    var rotIdx = 0;
    var powerIdx = 1;
    var rainLock = false;
    var stepListVisible = false;
    var watchDetached = false;
    var lastVectorAtMs = -1;
    var vectorReqAtMs = -1;
    var droughtReported = false;
    var mutedCallId = -1;
    var rawVector = null;
    var vectorScene = (0, fsm_helpers_1.emptyScene)();
    var nav = (0, fsm_helpers_1.emptyNav)();
    var steps = [];
    var stepsRev = 0;
    var callAlert = (0, fsm_helpers_1.emptyCallAlert)();
    var initMs = typeof cfg.nowMs === 'number' ? cfg.nowMs : Date.now();
    var clockText = (0, fsm_helpers_1.formatVnClock)(initMs);
    var lunarLine = (0, lunar_1.formatLunarIdleLine)(initMs);
    function nextSeq() {
        seq = (seq + 1) & 0xFF;
        return seq;
    }
    function currentLayout() {
        return (0, safe_area_1.computeSafeLayout)(archetype, screenW, screenH, cornerRadiusPx, safe_area_1.ROTATIONS_DEG[rotIdx], safe_area_1.POWER_MODES[powerIdx]);
    }
    function screenPolicy() {
        var mode = safe_area_1.POWER_MODES[powerIdx];
        if (phase !== 'NAVIGATING')
            return { keepScreenOn: false, dimmed: false, powerMode: mode };
        var keepOn = nav.wakeScreenNow || mode === 'ALWAYS_ON' || mode === 'AUTO_ECO';
        return { keepScreenOn: keepOn, dimmed: !nav.wakeScreenNow && mode === 'DIM_SLEEP', powerMode: mode };
    }
    function notifyPolicy() {
        if (cfg.onScreenPolicyChange)
            cfg.onScreenPolicyChange(screenPolicy());
    }
    function emitEvent(eventType, p1, p2) {
        var bytes = (0, uwp_1.encodeWatchEvent)({
            seq: nextSeq(), flags: 0, tripId: tripId >= 0 ? tripId : 0, eventType: eventType,
            param1: p1, param2: p2, watchBatPct: batPct, rssiNeg: rssiNeg
        });
        if (cfg.onWatchEventBytes)
            cfg.onWatchEventBytes(bytes);
        if (cfg.onWatchEventBase64)
            cfg.onWatchEventBase64((0, uwp_1.encodeBase64Wrap)(bytes, uwp_1.DEFAULT_BASE64_MAX_CHARS));
    }
    function reprojectVector() {
        vectorScene = rawVector ? (0, safe_area_1.projectVectorFrameToCanvas)(rawVector, currentLayout().canvasBox, maxVectorPts) : (0, fsm_helpers_1.emptyScene)();
    }
    function resetDrought(nowMs) {
        vectorReqAtMs = nowMs;
        lastVectorAtMs = -1;
        droughtReported = false;
    }
    function enterIdle() {
        phase = 'IDLE';
        tripId = -1;
        watchDetached = false;
        stepListVisible = false;
        nav = (0, fsm_helpers_1.emptyNav)();
        steps = [];
        stepsRev += 1;
        cw.reset();
        rawVector = null;
        vectorScene = (0, fsm_helpers_1.emptyScene)();
        lastVectorAtMs = -1;
        vectorReqAtMs = -1;
        droughtReported = false;
        notifyPolicy();
    }
    function handleNav02(f, nowMs) {
        cw.markPacket(nowMs);
        if (!f.stateFlags.navActive && !f.stateFlags.arrived) {
            enterIdle();
            return;
        }
        var prevEco = nav.ecoFrozen;
        if (tripId !== f.tripId) {
            tripId = f.tripId;
            steps = [];
            stepsRev += 1;
            watchDetached = false;
            rawVector = null;
            vectorScene = (0, fsm_helpers_1.emptyScene)();
            resetDrought(nowMs);
        }
        var eco = f.zones.ecoHudMode || f.maneuverDistM > fsm_helpers_1.LONG_STRAIGHT_FREEZE_M;
        phase = f.stateFlags.arrived ? 'ARRIVED' : 'NAVIGATING';
        nav = (0, fsm_helpers_1.buildNavSnapshot)(f, eco);
        var freeze = !f.stateFlags.navActive || f.stateFlags.arrived || f.stateFlags.offRoute ||
            f.stateFlags.inTunnel || f.stateFlags.gpsWeak;
        cw.anchor(f.maneuverDistM, f.speedKphX10, nowMs, freeze);
        if ((0, fsm_helpers_1.upsertStep)(steps, f.maneuverId, f.maneuverDistM, f.streetUtf8))
            stepsRev += 1;
        if (safe_area_1.WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && !eco) {
            if (prevEco)
                resetDrought(nowMs);
            else if (vectorReqAtMs < 0)
                vectorReqAtMs = nowMs;
        }
        notifyPolicy();
        if (f.hapticCode > 0)
            hap.trigger(f.hapticCode, nowMs);
    }
    function handleCall06(f, nowMs) {
        cw.markPacket(nowMs);
        if (f.callFlags.callEndedOrAnswered) {
            if (callAlert.visible && f.callId === callAlert.callId) {
                callAlert.visible = false;
                hap.stopCallLoop();
            }
            if (f.callId === mutedCallId)
                mutedCallId = -1;
            return;
        }
        callAlert = {
            visible: true, callId: f.callId, appId: f.appId, appName: (0, fsm_helpers_1.callAppName)(f.appId),
            caller: f.callerUtf8, isVideo: f.callFlags.isVideoCall, bannerHeightPct: fsm_helpers_1.CALL_BANNER_PCT
        };
        if (f.callFlags.ringingLoop && f.callId !== mutedCallId)
            hap.trigger(10, nowMs);
    }
    function handleFrame(frame, nowMs) {
        if (frame.msgType === 0x01) {
            cw.markPacket(nowMs);
            return { ok: true, msgType: 0x01 };
        }
        if (frame.msgType === 0x02) {
            handleNav02(frame, nowMs);
            return { ok: true, msgType: 0x02 };
        }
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
        if (frame.msgType === 0x04)
            return { ok: true, msgType: 0x04 };
        if (frame.msgType === 0x06) {
            handleCall06(frame, nowMs);
            return { ok: true, msgType: 0x06 };
        }
        return { ok: false, msgType: frame.msgType };
    }
    function tick(nowMs) {
        clockText = (0, fsm_helpers_1.formatVnClock)(nowMs);
        if (phase === 'IDLE')
            lunarLine = (0, lunar_1.formatLunarIdleLine)(nowMs);
        var isNav = phase === 'NAVIGATING';
        var stepRes = cw.step(nowMs, isNav);
        if (stepRes.triggerLinkLost)
            hap.trigger(9, nowMs);
        var droughtTriggered = false;
        if (isNav && safe_area_1.WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && !nav.ecoFrozen && !droughtReported) {
            var baseTs = lastVectorAtMs >= 0 ? lastVectorAtMs : vectorReqAtMs;
            if (baseTs < 0 || nowMs < baseTs) {
                vectorReqAtMs = nowMs;
                if (lastVectorAtMs >= 0)
                    lastVectorAtMs = nowMs;
                baseTs = nowMs;
            }
            if (nowMs - baseTs > fsm_helpers_1.DROUGHT_MS) {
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
        handleBase64Message: function (b64, nowMs) {
            try {
                return handleFrame((0, uwp_1.decodeBase64Frame)(b64, uwp_1.DEFAULT_BASE64_MAX_CHARS), nowMs);
            }
            catch (err) {
                return { ok: false, error: err instanceof Error ? err.message : 'decode_error' };
            }
        },
        tick: tick,
        cycleWatchStyle: function (nowMs) {
            styleIdx = (styleIdx + 1) % safe_area_1.WATCH_STYLES.length;
            if (safe_area_1.WATCH_STYLES[styleIdx] === 'MAP_VISUAL' && phase === 'NAVIGATING' && !nav.ecoFrozen)
                resetDrought(nowMs);
            emitEvent(18, styleIdx, 0);
        },
        rotateNext: function () { rotIdx = (rotIdx + 1) % safe_area_1.ROTATIONS_DEG.length; reprojectVector(); },
        cyclePowerMode: function () { powerIdx = (powerIdx + 1) % safe_area_1.POWER_MODES.length; notifyPolicy(); },
        setRainLock: function (locked) { rainLock = locked; if (rainLock)
            stepListVisible = false; },
        toggleStepList: function () { if (!rainLock)
            stepListVisible = !stepListVisible; },
        muteCallAlert: function () {
            if (callAlert.visible) {
                mutedCallId = callAlert.callId;
                hap.stopCallLoop();
                emitEvent(17, callAlert.callId, 0);
            }
        },
        reportSpeedCam: function () { emitEvent(1, 0, 0); },
        stopNav: function () { emitEvent(8, 0, 0); enterIdle(); },
        detachWatch: function () { watchDetached = true; emitEvent(9, 0, 0); },
        resyncTrip: function () { watchDetached = false; emitEvent(10, 0, 0); },
        enterIdle: enterIdle,
        destroy: function () { callAlert.visible = false; mutedCallId = -1; hap.cancelAll(); enterIdle(); },
        getViewModel: function () {
            var dist = phase === 'NAVIGATING' ? cw.getDisplayDistM() : nav.maneuverDistM;
            return {
                phase: phase, tripId: tripId >= 0 ? tripId : 0, watchStyle: safe_area_1.WATCH_STYLES[styleIdx],
                rotationDeg: safe_area_1.ROTATIONS_DEG[rotIdx], powerMode: safe_area_1.POWER_MODES[powerIdx], layout: currentLayout(),
                screenPolicy: screenPolicy(), clockText: clockText, lunarLine: lunarLine,
                distanceText: (0, fsm_helpers_1.formatDist)(dist), displayDistM: dist, streetText: nav.streetUtf8,
                maneuverId: nav.maneuverId, nextManeuverId: nav.nextManeuverId, roundaboutExit: nav.roundaboutExit,
                speedKph: nav.speedKph, speedLimitKph: nav.speedLimitKph,
                speedLimitBorder: (0, safe_area_1.getSpeedLimitBorderColor)(nav.speedLimitVerified),
                accentColor: (0, safe_area_1.getStateAccentColor)(nav.speedExceeded, nav.offRoute, dist),
                camType: nav.camType, camDistM: nav.camDistM, zoneFlags: nav.zoneFlags,
                etaText: nav.etaMin > 0 ? String(nav.etaMin) + 'p' : '--',
                remKmText: nav.totalRemHm > 0 ? (nav.totalRemHm / 10).toFixed(1) + ' km' : '--',
                autoEcoPill: nav.ecoFrozen, linkState: cw.getLinkState(), watchDetached: watchDetached,
                rainLock: rainLock, showBottomBar: !rainLock && phase !== 'IDLE',
                stepListVisible: !rainLock && stepListVisible, steps: steps.slice(), stepsRev: stepsRev,
                hasVectorScene: rawVector !== null, vectorScene: vectorScene, callAlert: (0, fsm_helpers_1.cloneCallAlert)(callAlert)
            };
        }
    };
}
