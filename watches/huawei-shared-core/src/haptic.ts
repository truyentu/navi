// Zero-SDK setTimeout-emulated haptic scheduler (ArkTS strict & ES5.1 compatible).
// Enforces >= 15s nav cooldown; exempts P0 safety codes: 8 (Arrived), 9 (LinkLost), 10 (CallLoop).

export type VibrateMode = 'short' | 'long';

export interface HapticPulseStep {
  delayMs: number;
  mode: VibrateMode;
}

export interface HapticTimers {
  setTimeout: (fn: () => void, ms: number) => number;
  clearTimeout: (id: number) => void;
}

export interface HapticOptions {
  vibrateFn?: (mode: VibrateMode) => void;
  timers?: HapticTimers;
  cooldownMs?: number;
  maxCallLoopMs?: number;
}

export interface HapticScheduler {
  trigger: (hapticCode: number, nowMs: number) => boolean;
  stopCallLoop: () => void;
  cancelAll: () => void;
  isCallLoopActive: () => boolean;
  getActiveTimerCount: () => number;
}

export const DEFAULT_COOLDOWN_MS: number = 15000;
export const CALL_LOOP_INTERVAL_MS: number = 1400;
export const MAX_CALL_LOOP_MS: number = 60000;

export function getHapticPattern(code: number): HapticPulseStep[] | null {
  if (code === 1) return [{ delayMs: 0, mode: 'short' }];
  if (code === 2) return [{ delayMs: 0, mode: 'short' }, { delayMs: 180, mode: 'short' }];
  if (code === 3) return [{ delayMs: 0, mode: 'long' }];
  if (code === 4) return [{ delayMs: 0, mode: 'long' }, { delayMs: 280, mode: 'short' }, { delayMs: 460, mode: 'short' }];
  if (code === 5) return [{ delayMs: 0, mode: 'short' }, { delayMs: 160, mode: 'long' }];
  if (code === 6) return [{ delayMs: 0, mode: 'long' }, { delayMs: 300, mode: 'long' }];
  if (code === 7) return [{ delayMs: 0, mode: 'short' }, { delayMs: 160, mode: 'short' }, { delayMs: 320, mode: 'long' }];
  if (code === 8) return [{ delayMs: 0, mode: 'long' }, { delayMs: 280, mode: 'short' }];
  if (code === 9) return [{ delayMs: 0, mode: 'long' }, { delayMs: 350, mode: 'short' }, { delayMs: 550, mode: 'long' }];
  if (code === 10) return [{ delayMs: 0, mode: 'long' }, { delayMs: 320, mode: 'short' }];
  return null;
}

export function createHapticScheduler(opts?: HapticOptions): HapticScheduler {
  const cfg: HapticOptions = opts || {};
  const vibrateFn = cfg.vibrateFn;
  const timers = cfg.timers;
  const cooldownMs = typeof cfg.cooldownMs === 'number' && isFinite(cfg.cooldownMs) && cfg.cooldownMs >= DEFAULT_COOLDOWN_MS
    ? cfg.cooldownMs : DEFAULT_COOLDOWN_MS;
  const maxCallLoopMs = typeof cfg.maxCallLoopMs === 'number' && isFinite(cfg.maxCallLoopMs) && cfg.maxCallLoopMs > 0
    ? cfg.maxCallLoopMs : MAX_CALL_LOOP_MS;

  let lastNavHapticAtMs = -100000;
  let activeTimerIds: number[] = [];
  let callLoopTimerId: number | null = null;
  let callLoopActive = false;
  let callLoopElapsedMs = 0;

  function firePulse(mode: VibrateMode): void {
    if (!vibrateFn) return;
    try { vibrateFn(mode); } catch (_e) {}
  }

  function removeTimerId(id: number): void {
    const idx = activeTimerIds.indexOf(id);
    if (idx >= 0) activeTimerIds.splice(idx, 1);
  }

  function clearPulseTimers(): void {
    if (timers) {
      for (let i = 0; i < activeTimerIds.length; i += 1) {
        timers.clearTimeout(activeTimerIds[i]);
      }
    }
    activeTimerIds = [];
  }

  function scheduleStep(step: HapticPulseStep): void {
    if (step.delayMs === 0 || !timers) {
      firePulse(step.mode);
      return;
    }
    let tid = 0;
    tid = timers.setTimeout(() => {
      removeTimerId(tid);
      firePulse(step.mode);
    }, step.delayMs);
    activeTimerIds.push(tid);
  }

  function scheduleSequence(steps: HapticPulseStep[]): void {
    for (let i = 0; i < steps.length; i += 1) scheduleStep(steps[i]);
  }

  function stopCallLoop(): void {
    callLoopActive = false;
    callLoopElapsedMs = 0;
    if (callLoopTimerId !== null && timers) timers.clearTimeout(callLoopTimerId);
    callLoopTimerId = null;
    clearPulseTimers();
  }

  function scheduleNextCallLoop(): void {
    if (!callLoopActive) return;
    if (callLoopElapsedMs >= maxCallLoopMs) {
      stopCallLoop();
      return;
    }
    const callPattern = getHapticPattern(10);
    if (callPattern) scheduleSequence(callPattern);
    if (timers) {
      callLoopTimerId = timers.setTimeout(() => {
        callLoopTimerId = null;
        callLoopElapsedMs += CALL_LOOP_INTERVAL_MS;
        if (callLoopActive) scheduleNextCallLoop();
      }, CALL_LOOP_INTERVAL_MS);
    }
  }

  function trigger(hapticCode: number, nowMs: number): boolean {
    const pattern = getHapticPattern(hapticCode);
    if (!pattern) return false;
    if (hapticCode === 10) {
      callLoopElapsedMs = 0;
      if (!callLoopActive) {
        callLoopActive = true;
        scheduleNextCallLoop();
      }
      return true;
    }
    if (typeof nowMs !== 'number' || !isFinite(nowMs)) return false;
    if (nowMs < lastNavHapticAtMs) {
      lastNavHapticAtMs = nowMs - cooldownMs;
    }
    const isExempt = hapticCode === 8 || hapticCode === 9;
    if (!isExempt && nowMs - lastNavHapticAtMs < cooldownMs) return false;
    if (!isExempt) lastNavHapticAtMs = nowMs;
    clearPulseTimers();
    scheduleSequence(pattern);
    return true;
  }

  return {
    trigger: trigger,
    stopCallLoop: stopCallLoop,
    cancelAll: stopCallLoop,
    isCallLoopActive: (): boolean => callLoopActive,
    getActiveTimerCount: (): number => activeTimerIds.length + (callLoopTimerId !== null ? 1 : 0)
  };
}
