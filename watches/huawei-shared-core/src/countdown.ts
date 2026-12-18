// Zero-SDK MCU 4-5 Hz distance countdown & 5s/10s link Watchdog (ArkTS strict & ES5.1 safe).
// Clock rollback safe: re-baselines timestamps if RTOS clock jumps backwards.

export type LinkState = 'IDLE' | 'OK' | 'STALE' | 'LOST';

export interface CountdownStepResult {
  displayDistM: number;
  linkState: LinkState;
  triggerLinkLost: boolean;
}

export interface CountdownWatchdog {
  markPacket: (nowMs: number) => void;
  anchor: (distM: number, speedKphX10: number, nowMs: number, freeze: boolean) => void;
  step: (nowMs: number, isNavigating: boolean) => CountdownStepResult;
  reset: () => void;
  getDisplayDistM: () => number;
  getLinkState: () => LinkState;
}

const MAX_EXTRAPOLATION_MS = 1500;
const STALE_MS = 5000;
const LOST_MS = 10000;

export function createCountdownWatchdog(): CountdownWatchdog {
  let anchorDistM = 0;
  let displayDistM = 0;
  let speedMps = 0;
  let anchorAtMs = -1;
  let cdFrozen = true;
  let lastPacketAtMs = -1;
  let linkState: LinkState = 'IDLE';
  let lostFired = false;

  function markPacket(nowMs: number): void {
    lastPacketAtMs = nowMs;
    linkState = 'OK';
    lostFired = false;
  }

  function anchor(distM: number, speedKphX10: number, nowMs: number, freeze: boolean): void {
    anchorDistM = distM > 0 ? Math.round(distM) : 0;
    displayDistM = anchorDistM;
    speedMps = speedKphX10 > 0 ? speedKphX10 / 36.0 : 0;
    anchorAtMs = nowMs;
    cdFrozen = freeze || speedMps <= 0;
  }

  function step(nowMs: number, isNavigating: boolean): CountdownStepResult {
    let triggerLinkLost = false;
    if (!isNavigating) {
      linkState = 'IDLE';
      return { displayDistM: displayDistM, linkState: linkState, triggerLinkLost: false };
    }
    if (lastPacketAtMs >= 0) {
      if (nowMs < lastPacketAtMs) lastPacketAtMs = nowMs;
      const silence = nowMs - lastPacketAtMs;
      if (silence > LOST_MS) {
        linkState = 'LOST';
        if (!lostFired) {
          lostFired = true;
          triggerLinkLost = true;
        }
      } else if (silence > STALE_MS) {
        linkState = 'STALE';
      } else {
        linkState = 'OK';
      }
    }
    if (!cdFrozen && linkState === 'OK' && anchorAtMs >= 0) {
      if (nowMs < anchorAtMs) {
        anchorAtMs = nowMs;
        anchorDistM = displayDistM;
      }
      const elapsed = nowMs - anchorAtMs;
      const clamped = elapsed < MAX_EXTRAPOLATION_MS ? elapsed : MAX_EXTRAPOLATION_MS;
      const nextDist = Math.round(anchorDistM - (speedMps * clamped) / 1000.0);
      displayDistM = nextDist > 0 ? nextDist : 0;
    }
    return { displayDistM: displayDistM, linkState: linkState, triggerLinkLost: triggerLinkLost };
  }

  function reset(): void {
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
    getDisplayDistM: (): number => displayDistM,
    getLinkState: (): LinkState => linkState
  };
}
