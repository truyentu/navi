// Zero-SDK pure helpers & state types for Trip FSM (ArkTS strict & ES5.1 compatible).
import { NavTelemetryFrame } from './uwp';
import { PowerMode, ProjectedVectorScene, SafeLayout, WatchArchetype, WatchStyle } from './safe_area';
import { HapticTimers, VibrateMode } from './haptic';
import { LinkState } from './countdown';

export type TripPhase = 'IDLE' | 'NAVIGATING' | 'ARRIVED';

export interface StepItem { maneuverId: number; distM: number; street: string; }
export interface CallBannerView {
  visible: boolean; callId: number; appId: number; appName: string;
  caller: string; isVideo: boolean; bannerHeightPct: number;
}
export interface ScreenPolicy { keepScreenOn: boolean; dimmed: boolean; powerMode: PowerMode; }
export interface FrameResult { ok: boolean; msgType?: number; error?: string; }
export interface TickResult { displayDistM: number; linkState: LinkState; droughtTriggered: boolean; }
export interface WatchFsmOptions {
  archetype?: WatchArchetype; screenW?: number; screenH?: number; cornerRadiusPx?: number;
  maxVectorPts?: number; nowMs?: number; batteryPct?: number; rssiNeg?: number;
  vibrateFn?: (mode: VibrateMode) => void; timers?: HapticTimers;
  onWatchEventBytes?: (bytes: number[]) => void; onWatchEventBase64?: (b64: string) => void;
  onScreenPolicyChange?: (policy: ScreenPolicy) => void;
}
export interface WatchViewModel {
  phase: TripPhase; tripId: number; watchStyle: WatchStyle; rotationDeg: number;
  powerMode: PowerMode; layout: SafeLayout; screenPolicy: ScreenPolicy;
  clockText: string; lunarLine: string; distanceText: string; displayDistM: number;
  streetText: string; maneuverId: number; nextManeuverId: number; roundaboutExit: number;
  speedKph: number; speedLimitKph: number; speedLimitBorder: string; accentColor: string;
  camType: number; camDistM: number; zoneFlags: number; etaText: string; remKmText: string;
  autoEcoPill: boolean; linkState: LinkState; watchDetached: boolean;
  rainLock: boolean; showBottomBar: boolean; stepListVisible: boolean;
  steps: StepItem[]; stepsRev: number; hasVectorScene: boolean; vectorScene: ProjectedVectorScene;
  callAlert: CallBannerView;
}
export interface NavSnapshot {
  speedKph: number; speedLimitKph: number; speedLimitVerified: boolean; speedExceeded: boolean;
  offRoute: boolean; wakeScreenNow: boolean; camType: number; camDistM: number;
  maneuverId: number; nextManeuverId: number; roundaboutExit: number; maneuverDistM: number;
  etaMin: number; totalRemHm: number; zoneFlags: number; streetUtf8: string; ecoFrozen: boolean;
}

export const LONG_STRAIGHT_FREEZE_M = 800;
export const DROUGHT_MS = 5000;
export const MAX_STEPS = 6;
export const CALL_BANNER_PCT = 38;
const VN_TZ_OFFSET_MS = 7 * 3600 * 1000;

export function emptyNav(): NavSnapshot {
  return {
    speedKph: 0, speedLimitKph: 0, speedLimitVerified: false, speedExceeded: false,
    offRoute: false, wakeScreenNow: false, camType: 0, camDistM: 0, maneuverId: 0,
    nextManeuverId: 0, roundaboutExit: 0, maneuverDistM: 0, etaMin: 0, totalRemHm: 0,
    zoneFlags: 0, streetUtf8: '', ecoFrozen: false
  };
}

export function buildNavSnapshot(f: NavTelemetryFrame, ecoFrozen: boolean): NavSnapshot {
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

export function clampInt(v: number | undefined, def: number, lo: number, hi: number): number {
  if (typeof v !== 'number' || !isFinite(v)) return def;
  const n = Math.round(v);
  return n < lo ? lo : (n > hi ? hi : n);
}

function pad2(n: number): string {
  return n < 10 ? '0' + String(n) : String(n);
}

export function formatVnClock(utcMs: number): string {
  const d = new Date(utcMs + VN_TZ_OFFSET_MS);
  return pad2(d.getUTCHours()) + ':' + pad2(d.getUTCMinutes());
}

export function formatDist(m: number): string {
  const v = m > 0 ? Math.round(m) : 0;
  return v >= 1000 ? (v / 1000).toFixed(1) + ' km' : String(v) + ' m';
}

export function callAppName(id: number): string {
  if (id === 1) return 'Zalo';
  if (id === 2) return 'Messenger';
  if (id === 3) return 'Telegram';
  if (id === 4) return 'Viber';
  if (id === 5) return 'WhatsApp';
  return 'Cuộc gọi';
}

export function emptyScene(): ProjectedVectorScene {
  return { route: [], sideSegs: [], pois: [] };
}

export function emptyCallAlert(): CallBannerView {
  return {
    visible: false, callId: 0, appId: 0, appName: '',
    caller: '', isVideo: false, bannerHeightPct: CALL_BANNER_PCT
  };
}

export function cloneCallAlert(src: CallBannerView): CallBannerView {
  return {
    visible: src.visible, callId: src.callId, appId: src.appId, appName: src.appName,
    caller: src.caller, isVideo: src.isVideo, bannerHeightPct: src.bannerHeightPct
  };
}

export function upsertStep(steps: StepItem[], mid: number, distM: number, street: string): boolean {
  if (!street) return false;
  if (steps.length > 0 && steps[0].street === street && steps[0].maneuverId === mid) {
    if (steps[0].distM !== distM) {
      steps[0].distM = distM;
      return true;
    }
    return false;
  }
  steps.unshift({ maneuverId: mid, distM: distM, street: street });
  if (steps.length > MAX_STEPS) steps.pop();
  return true;
}
