"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.CALL_BANNER_PCT = exports.MAX_STEPS = exports.DROUGHT_MS = exports.LONG_STRAIGHT_FREEZE_M = void 0;
exports.emptyNav = emptyNav;
exports.buildNavSnapshot = buildNavSnapshot;
exports.clampInt = clampInt;
exports.formatVnClock = formatVnClock;
exports.formatDist = formatDist;
exports.callAppName = callAppName;
exports.emptyScene = emptyScene;
exports.emptyCallAlert = emptyCallAlert;
exports.cloneCallAlert = cloneCallAlert;
exports.upsertStep = upsertStep;
exports.LONG_STRAIGHT_FREEZE_M = 800;
exports.DROUGHT_MS = 5000;
exports.MAX_STEPS = 6;
exports.CALL_BANNER_PCT = 38;
var VN_TZ_OFFSET_MS = 7 * 3600 * 1000;
function emptyNav() {
    return {
        speedKph: 0, speedLimitKph: 0, speedLimitVerified: false, speedExceeded: false,
        offRoute: false, wakeScreenNow: false, camType: 0, camDistM: 0, maneuverId: 0,
        nextManeuverId: 0, roundaboutExit: 0, maneuverDistM: 0, etaMin: 0, totalRemHm: 0,
        zoneFlags: 0, streetUtf8: '', ecoFrozen: false
    };
}
function buildNavSnapshot(f, ecoFrozen) {
    return {
        speedKph: Math.round(f.speedKphX10 / 10), speedLimitKph: f.speedLimitKph,
        speedLimitVerified: f.stateFlags.speedLimitVerified, speedExceeded: f.stateFlags.speedExceeded,
        offRoute: f.stateFlags.offRoute, wakeScreenNow: f.stateFlags.wakeScreenNow,
        camType: f.camType, camDistM: f.camDistM, maneuverId: f.maneuverId,
        nextManeuverId: f.nextManeuverId, roundaboutExit: f.roundaboutExit,
        maneuverDistM: f.maneuverDistM, etaMin: f.etaMin, totalRemHm: f.totalRemHm,
        zoneFlags: f.zoneFlags, streetUtf8: f.streetUtf8, ecoFrozen: ecoFrozen
    };
}
function clampInt(v, def, lo, hi) {
    if (typeof v !== 'number' || !isFinite(v))
        return def;
    var n = Math.round(v);
    return n < lo ? lo : (n > hi ? hi : n);
}
function pad2(n) {
    return n < 10 ? '0' + String(n) : String(n);
}
function formatVnClock(utcMs) {
    var d = new Date(utcMs + VN_TZ_OFFSET_MS);
    return pad2(d.getUTCHours()) + ':' + pad2(d.getUTCMinutes());
}
function formatDist(m) {
    var v = m > 0 ? Math.round(m) : 0;
    return v >= 1000 ? (v / 1000).toFixed(1) + ' km' : String(v) + ' m';
}
function callAppName(id) {
    if (id === 1)
        return 'Zalo';
    if (id === 2)
        return 'Messenger';
    if (id === 3)
        return 'Telegram';
    if (id === 4)
        return 'Viber';
    if (id === 5)
        return 'WhatsApp';
    return 'Cuộc gọi';
}
function emptyScene() {
    return { route: [], sideSegs: [], pois: [] };
}
function emptyCallAlert() {
    return {
        visible: false, callId: 0, appId: 0, appName: '',
        caller: '', isVideo: false, bannerHeightPct: exports.CALL_BANNER_PCT
    };
}
function cloneCallAlert(src) {
    return {
        visible: src.visible, callId: src.callId, appId: src.appId, appName: src.appName,
        caller: src.caller, isVideo: src.isVideo, bannerHeightPct: src.bannerHeightPct
    };
}
function upsertStep(steps, mid, distM, street) {
    if (!street)
        return false;
    if (steps.length > 0 && steps[0].street === street && steps[0].maneuverId === mid) {
        if (steps[0].distM !== distM) {
            steps[0].distM = distM;
            return true;
        }
        return false;
    }
    steps.unshift({ maneuverId: mid, distM: distM, street: street });
    if (steps.length > exports.MAX_STEPS)
        steps.pop();
    return true;
}
