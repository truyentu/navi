"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.createCountdownWatchdog = createCountdownWatchdog;
var MAX_EXTRAPOLATION_MS = 1500;
var STALE_MS = 5000;
var LOST_MS = 10000;
function createCountdownWatchdog() {
    var anchorDistM = 0;
    var displayDistM = 0;
    var speedMps = 0;
    var anchorAtMs = -1;
    var cdFrozen = true;
    var lastPacketAtMs = -1;
    var linkState = 'IDLE';
    var lostFired = false;
    function markPacket(nowMs) {
        lastPacketAtMs = nowMs;
        linkState = 'OK';
        lostFired = false;
    }
    function anchor(distM, speedKphX10, nowMs, freeze) {
        anchorDistM = distM > 0 ? Math.round(distM) : 0;
        displayDistM = anchorDistM;
        speedMps = speedKphX10 > 0 ? speedKphX10 / 36.0 : 0;
        anchorAtMs = nowMs;
        cdFrozen = freeze || speedMps <= 0;
    }
    function step(nowMs, isNavigating) {
        var triggerLinkLost = false;
        if (!isNavigating) {
            linkState = 'IDLE';
            return { displayDistM: displayDistM, linkState: linkState, triggerLinkLost: false };
        }
        if (lastPacketAtMs >= 0) {
            if (nowMs < lastPacketAtMs)
                lastPacketAtMs = nowMs;
            var silence = nowMs - lastPacketAtMs;
            if (silence > LOST_MS) {
                linkState = 'LOST';
                if (!lostFired) {
                    lostFired = true;
                    triggerLinkLost = true;
                }
            }
            else if (silence > STALE_MS) {
                linkState = 'STALE';
            }
            else {
                linkState = 'OK';
            }
        }
        if (!cdFrozen && linkState === 'OK' && anchorAtMs >= 0) {
            if (nowMs < anchorAtMs) {
                anchorAtMs = nowMs;
                anchorDistM = displayDistM;
            }
            var elapsed = nowMs - anchorAtMs;
            var clamped = elapsed < MAX_EXTRAPOLATION_MS ? elapsed : MAX_EXTRAPOLATION_MS;
            var nextDist = Math.round(anchorDistM - (speedMps * clamped) / 1000.0);
            displayDistM = nextDist > 0 ? nextDist : 0;
        }
        return { displayDistM: displayDistM, linkState: linkState, triggerLinkLost: triggerLinkLost };
    }
    function reset() {
        anchorDistM = 0;
        displayDistM = 0;
        speedMps = 0;
        anchorAtMs = -1;
        cdFrozen = true;
        lastPacketAtMs = -1;
        linkState = 'IDLE';
        lostFired = false;
    }
    return {
        markPacket: markPacket,
        anchor: anchor,
        step: step,
        reset: reset,
        getDisplayDistM: function () { return displayDistM; },
        getLinkState: function () { return linkState; }
    };
}
