// Zero-SDK Safe-Area & 1 Hz Vector Canvas projection math (Watch Fit 5 408x480 & Round 466x466).

export type WatchArchetype = 'RECT' | 'ROUND';
export type PowerMode = 'ALWAYS_ON' | 'AUTO_ECO' | 'DIM_SLEEP' | 'TRUE_BLACK_OLED';
export type WatchStyle = 'MAP_VISUAL' | 'ARROW_MINIMAL' | 'LANE_HUD_3D' | 'RADAR_SPLIT_SPORT';

export interface CanvasRect { x: number; y: number; w: number; h: number; }
export interface ProjectedPoint { x: number; y: number; }
export interface ProjectedSegment { x1: number; y1: number; x2: number; y2: number; }
export interface ProjectedPoi { x: number; y: number; camType: number; }
export interface ProjectedVectorScene {
  route: ProjectedPoint[];
  sideSegs: ProjectedSegment[];
  pois: ProjectedPoi[];
}
export interface VectorInput {
  routePts: number[][];
  sideSegs: number[][];
  pois: number[][];
}
export interface SafeLayout {
  archetype: WatchArchetype;
  rotationDeg: number;
  isLandscape: boolean;
  width: number;
  height: number;
  padX: number;
  padY: number;
  bgColor: string;
  splitPct: number[] | null;
  canvasBox: CanvasRect;
  clockPx: number;
  distancePx: number;
  streetPx: number;
  speedPx: number;
  lineHeightVnPct: number;
}

export const WATCH_STYLES: WatchStyle[] = [
  'MAP_VISUAL', 'ARROW_MINIMAL', 'LANE_HUD_3D', 'RADAR_SPLIT_SPORT'
];
export const ROTATIONS_DEG: number[] = [0, 90, 180, 270];
export const POWER_MODES: PowerMode[] = ['ALWAYS_ON', 'AUTO_ECO', 'DIM_SLEEP', 'TRUE_BLACK_OLED'];

const RECT_CORNER_RATIO = 0.293;
const RECT_CORNER_PAD = 6;
const ROUND_PAD_PX = 16;
const COLOR_OLED_BLACK = '#000000';
const COLOR_CRUISE = '#00E5FF';
const COLOR_PREPARE = '#FFB300';
const COLOR_TURN = '#00E676';
const COLOR_ALERT = '#FF1744';
const COLOR_REF_LIMIT = '#94A3B8';

function clamp(val: number, lo: number, hi: number): number {
  if (val < lo) return lo;
  if (val > hi) return hi;
  return val;
}

export function normalizeRotation(deg: number): number {
  if (deg === 90 || deg === 180 || deg === 270) return deg;
  return 0;
}

export function computeRectCornerInset(cornerRadiusPx: number): number {
  const rc = cornerRadiusPx > 0 ? cornerRadiusPx : 0;
  return Math.ceil(RECT_CORNER_RATIO * rc) + RECT_CORNER_PAD;
}

export function computeRoundChordWidth(diameterPx: number, yPx: number, padPx?: number): number {
  const pad = typeof padPx === 'number' ? padPx : ROUND_PAD_PX;
  const r = diameterPx / 2;
  const dy = yPx - r;
  const inner = r * r - dy * dy;
  if (inner <= 0) return 0;
  const chord = Math.floor(2 * Math.sqrt(inner) - 2 * pad);
  return chord > 0 ? chord : 0;
}

export function computeSafeLayout(
  archetype: WatchArchetype,
  screenW: number,
  screenH: number,
  cornerRadiusPx: number,
  rotationDeg: number,
  _powerMode: PowerMode
): SafeLayout {
  const rot = normalizeRotation(rotationDeg);
  const isLandscape = rot === 90 || rot === 270;
  const width = isLandscape ? screenH : screenW;
  const height = isLandscape ? screenW : screenH;

  let padX = ROUND_PAD_PX;
  let padY = ROUND_PAD_PX;
  let canvasBox: CanvasRect;
  if (archetype === 'RECT') {
    const inset = computeRectCornerInset(cornerRadiusPx);
    padX = inset;
    padY = inset;
    const innerW = Math.max(64, width - 2 * padX);
    const innerH = Math.max(64, height - 2 * padY);
    canvasBox = isLandscape
      ? { x: padX, y: padY, w: Math.floor(innerW * 0.72), h: innerH }
      : { x: padX, y: padY + Math.floor(innerH * 0.16), w: innerW, h: Math.floor(innerH * 0.56) };
  } else {
    // Inscribed safe square inside circular bezel (R - pad) * sqrt(2) so all 4 corners stay visible
    const diam = width < height ? width : height;
    const safeR = Math.max(32, diam / 2 - ROUND_PAD_PX);
    const side = Math.floor(safeR * 1.4142);
    const left = Math.floor((width - side) / 2);
    const top = Math.floor((height - side) / 2);
    canvasBox = { x: left, y: top, w: side, h: side };
  }

  const wRef = archetype === 'ROUND' ? 466 : 408;
  const baseDim = width < height ? width : height;
  const scale = baseDim / wRef;
  return {
    archetype: archetype,
    rotationDeg: rot,
    isLandscape: isLandscape,
    width: width,
    height: height,
    padX: padX,
    padY: padY,
    bgColor: COLOR_OLED_BLACK,
    splitPct: archetype === 'RECT' && isLandscape ? [72, 28] : null,
    canvasBox: canvasBox,
    clockPx: clamp(Math.round(26 * scale), 24, 36),
    distancePx: clamp(Math.round(64 * scale), 44, 76),
    streetPx: clamp(Math.round(24 * scale), 18, 30),
    speedPx: clamp(Math.round(34 * scale), 24, 44),
    lineHeightVnPct: 125
  };
}

function mapIsoCoord(val: number, center: number, halfSpan: number, invert: boolean): number {
  const clamped = clamp(val, -127, 127);
  const ratio = clamped / 127.0;
  return Math.round(invert ? center - ratio * halfSpan : center + ratio * halfSpan);
}

export function projectVectorFrameToCanvas(
  frame: VectorInput,
  viewport: CanvasRect,
  maxRoutePts?: number
): ProjectedVectorScene {
  const ptCap = typeof maxRoutePts === 'number' ? clamp(maxRoutePts, 0, 90) : 45;
  const cx = viewport.x + viewport.w / 2;
  const cy = viewport.y + viewport.h / 2;
  const halfSpan = (viewport.w < viewport.h ? viewport.w : viewport.h) / 2;

  const route: ProjectedPoint[] = [];
  const srcPts = frame.routePts || [];
  const routeCount = srcPts.length < ptCap ? srcPts.length : ptCap;
  for (let i = 0; i < routeCount; i += 1) {
    const p = srcPts[i];
    route.push({ x: mapIsoCoord(p[0], cx, halfSpan, false), y: mapIsoCoord(p[1], cy, halfSpan, true) });
  }

  const sideSegs: ProjectedSegment[] = [];
  const srcSegs = frame.sideSegs || [];
  const segCount = srcSegs.length < 40 ? srcSegs.length : 40;
  for (let j = 0; j < segCount; j += 1) {
    const s = srcSegs[j];
    sideSegs.push({
      x1: mapIsoCoord(s[0], cx, halfSpan, false), y1: mapIsoCoord(s[1], cy, halfSpan, true),
      x2: mapIsoCoord(s[2], cx, halfSpan, false), y2: mapIsoCoord(s[3], cy, halfSpan, true)
    });
  }

  const pois: ProjectedPoi[] = [];
  const srcPois = frame.pois || [];
  const poiCount = srcPois.length < 6 ? srcPois.length : 6;
  for (let k = 0; k < poiCount; k += 1) {
    const q = srcPois[k];
    pois.push({ x: mapIsoCoord(q[0], cx, halfSpan, false), y: mapIsoCoord(q[1], cy, halfSpan, true), camType: q[2] });
  }
  return { route: route, sideSegs: sideSegs, pois: pois };
}

export function getStateAccentColor(speedExceeded: boolean, offRoute: boolean, maneuverDistM: number): string {
  if (speedExceeded || offRoute) return COLOR_ALERT;
  if (maneuverDistM <= 80) return COLOR_TURN;
  if (maneuverDistM <= 250) return COLOR_PREPARE;
  return COLOR_CRUISE;
}

export function getSpeedLimitBorderColor(verified: boolean): string {
  return verified ? COLOR_ALERT : COLOR_REF_LIMIT;
}
