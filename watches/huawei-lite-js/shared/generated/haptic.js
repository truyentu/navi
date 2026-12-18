"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.MAX_CALL_LOOP_MS = exports.CALL_LOOP_INTERVAL_MS = exports.DEFAULT_COOLDOWN_MS = void 0;
exports.getHapticPattern = getHapticPattern;
exports.createHapticScheduler = createHapticScheduler;
exports.DEFAULT_COOLDOWN_MS = 15000;
exports.CALL_LOOP_INTERVAL_MS = 1400;
exports.MAX_CALL_LOOP_MS = 60000;
function getHapticPattern(code) {
    if (code === 1)
        return [{ delayMs: 0, mode: 'short' }];
    if (code === 2)
        return [{ delayMs: 0, mode: 'short' }, { delayMs: 180, mode: 'short' }];
    if (code === 3)
        return [{ delayMs: 0, mode: 'long' }];
    if (code === 4)
        return [{ delayMs: 0, mode: 'long' }, { delayMs: 280, mode: 'short' }, { delayMs: 460, mode: 'short' }];
    if (code === 5)
        return [{ delayMs: 0, mode: 'short' }, { delayMs: 160, mode: 'long' }];
    if (code === 6)
        return [{ delayMs: 0, mode: 'long' }, { delayMs: 300, mode: 'long' }];
    if (code === 7)
        return [{ delayMs: 0, mode: 'short' }, { delayMs: 160, mode: 'short' }, { delayMs: 320, mode: 'long' }];
    if (code === 8)
        return [{ delayMs: 0, mode: 'long' }, { delayMs: 280, mode: 'short' }];
    if (code === 9)
        return [{ delayMs: 0, mode: 'long' }, { delayMs: 350, mode: 'short' }, { delayMs: 550, mode: 'long' }];
    if (code === 10)
        return [{ delayMs: 0, mode: 'long' }, { delayMs: 320, mode: 'short' }];
    return null;
}
function createHapticScheduler(opts) {
    var cfg = opts || {};
    var vibrateFn = cfg.vibrateFn;
    var timers = cfg.timers;
    var cooldownMs = typeof cfg.cooldownMs === 'number' && isFinite(cfg.cooldownMs) && cfg.cooldownMs >= exports.DEFAULT_COOLDOWN_MS
        ? cfg.cooldownMs : exports.DEFAULT_COOLDOWN_MS;
    var maxCallLoopMs = typeof cfg.maxCallLoopMs === 'number' && isFinite(cfg.maxCallLoopMs) && cfg.maxCallLoopMs > 0
        ? cfg.maxCallLoopMs : exports.MAX_CALL_LOOP_MS;
    var lastNavHapticAtMs = -100000;
    var activeTimerIds = [];
    var callLoopTimerId = null;
    var callLoopActive = false;
    var callLoopElapsedMs = 0;
    function firePulse(mode) {
        if (!vibrateFn)
            return;
        try {
            vibrateFn(mode);
        }
        catch (_e) { }
    }
    function removeTimerId(id) {
        var idx = activeTimerIds.indexOf(id);
        if (idx >= 0)
            activeTimerIds.splice(idx, 1);
    }
    function clearPulseTimers() {
        if (timers) {
            for (var i = 0; i < activeTimerIds.length; i += 1) {
                timers.clearTimeout(activeTimerIds[i]);
            }
        }
        activeTimerIds = [];
    }
    function scheduleStep(step) {
        if (step.delayMs === 0 || !timers) {
            firePulse(step.mode);
            return;
        }
        var tid = 0;
        tid = timers.setTimeout(function () {
            removeTimerId(tid);
            firePulse(step.mode);
        }, step.delayMs);
        activeTimerIds.push(tid);
    }
    function scheduleSequence(steps) {
        for (var i = 0; i < steps.length; i += 1)
            scheduleStep(steps[i]);
    }
    function stopCallLoop() {
        callLoopActive = false;
        callLoopElapsedMs = 0;
        if (callLoopTimerId !== null && timers)
            timers.clearTimeout(callLoopTimerId);
        callLoopTimerId = null;
        clearPulseTimers();
    }
    function scheduleNextCallLoop() {
        if (!callLoopActive)
            return;
        if (callLoopElapsedMs >= maxCallLoopMs) {
            stopCallLoop();
            return;
        }
        var callPattern = getHapticPattern(10);
        if (callPattern)
            scheduleSequence(callPattern);
        if (timers) {
            callLoopTimerId = timers.setTimeout(function () {
                callLoopTimerId = null;
                callLoopElapsedMs += exports.CALL_LOOP_INTERVAL_MS;
                if (callLoopActive)
                    scheduleNextCallLoop();
            }, exports.CALL_LOOP_INTERVAL_MS);
        }
    }
    function trigger(hapticCode, nowMs) {
        var pattern = getHapticPattern(hapticCode);
        if (!pattern)
            return false;
        if (hapticCode === 10) {
            callLoopElapsedMs = 0;
            if (!callLoopActive) {
                callLoopActive = true;
                scheduleNextCallLoop();
            }
            return true;
        }
        if (typeof nowMs !== 'number' || !isFinite(nowMs))
            return false;
        if (nowMs < lastNavHapticAtMs) {
            lastNavHapticAtMs = nowMs - cooldownMs;
        }
        var isExempt = hapticCode === 8 || hapticCode === 9;
        if (!isExempt && nowMs - lastNavHapticAtMs < cooldownMs)
            return false;
        if (!isExempt)
            lastNavHapticAtMs = nowMs;
        clearPulseTimers();
        scheduleSequence(pattern);
        return true;
    }
    return {
        trigger: trigger,
        stopCallLoop: stopCallLoop,
        cancelAll: stopCallLoop,
        isCallLoopActive: function () { return callLoopActive; },
        getActiveTimerCount: function () { return activeTimerIds.length + (callLoopTimerId !== null ? 1 : 0); }
    };
}
