// Zero-SDK UWP-NAV v1 packet codec (0x01..0x06) + Huawei Lite capability builders.
import {
  DEFAULT_BASE64_MAX_CHARS, checkRange, crc8Ccitt, decodeBase64, decodeUtf8Strict,
  encodeBase64Wrap, fail, readI16, readI8, readU16, readU32, writeU16, writeU32
} from './uwp_wire';

export { DEFAULT_BASE64_MAX_CHARS, crc8Ccitt, decodeBase64, encodeBase64Wrap };
export const UWP_MAGIC_V1: number = 0xA1;
const MAX_02_BYTES = 64, MAX_02_STREET = 33, MAX_03_BYTES = 600;
const MAX_04_CHUNK = 680, MAX_04_BYTES = 12 + MAX_04_CHUNK + 1;
const MAX_06_BYTES = 56, MAX_06_CALLER = 47;

export interface DeviceCapabilitiesFrame {
  msgType: 0x01; seq: number; flags: number; vendorId: number; formFactor: number;
  screenW: number; screenH: number; cornerRadiusPx: number; maxAppRamKb: number;
  maxMsgBytes: number; capFlags: number; colorDepthBits: number; maxVectorPts: number; watchAppVer: number;
}
export interface NavStateFlags {
  navActive: boolean; offRoute: boolean; inTunnel: boolean; arrived: boolean;
  speedExceeded: boolean; wakeScreenNow: boolean; gpsWeak: boolean; speedLimitVerified: boolean;
}
export interface NavZoneFlags {
  residentialZone: boolean; noLeftTurn: boolean; noRightTurn: boolean; noOvertaking: boolean;
  oddEvenParkingBan: boolean; peakHourBan: boolean; ecoHudMode: boolean;
}
export interface NavTelemetryFrame {
  msgType: 0x02; seq: number; flags: number; tripId: number; tsDeltaMs: number;
  speedKphX10: number; speedLimitKph: number; camType: number; camDistM: number;
  maneuverId: number; roundaboutExit: number; maneuverDistM: number; etaMin: number;
  totalRemHm: number; headingDeg: number; hapticCode: number; nextManeuverId: number;
  zoneFlags: number; streetUtf8: string; stateFlags: NavStateFlags; zones: NavZoneFlags;
}
export interface VectorPolylineFrame {
  msgType: 0x03; seq: number; flags: number; headingUpHint: boolean; scaleCmPerUnit: number;
  originDxM: number; originDyM: number; routePts: number[][]; sideSegs: number[][]; pois: number[][];
}
export interface MicroBitmapChunkFrame {
  msgType: 0x04; seq: number; flags: number; tripId: number; bitmapId: number;
  chunkIdx: number; chunkTotal: number; width: number; height: number; fmt: number; chunkData: number[];
}
export interface WatchEventFrame {
  msgType: 0x05; seq: number; flags: number; tripId: number; eventType: number;
  param1: number; param2: number; watchBatPct: number; rssiNeg: number;
}
export interface CallAlertFlags {
  ringingLoop: boolean; callEndedOrAnswered: boolean; isVideoCall: boolean;
}
export interface CallAlertFrame {
  msgType: 0x06; seq: number; flags: number; callId: number; appId: number;
  callerUtf8: string; callFlags: CallAlertFlags;
}
export type UwpFrame = DeviceCapabilitiesFrame | NavTelemetryFrame | VectorPolylineFrame |
  MicroBitmapChunkFrame | WatchEventFrame | CallAlertFrame;

export interface CapabilitiesInput {
  seq: number; flags: number; vendorId: number; formFactor: number; screenW: number; screenH: number;
  cornerRadiusPx: number; maxAppRamKb: number; maxMsgBytes: number; capFlags: number;
  colorDepthBits: number; maxVectorPts: number; watchAppVer: number;
}
export interface WatchEventInput {
  seq: number; flags: number; tripId: number; eventType: number;
  param1: number; param2: number; watchBatPct: number; rssiNeg: number;
}

function decode01(b: number[], seq: number, flags: number): DeviceCapabilitiesFrame {
  if (b.length !== 24) fail(b.length < 24 ? 'truncated_0x01' : 'overflow_0x01', String(b.length));
  const f: DeviceCapabilitiesFrame = {
    msgType: 0x01, seq: seq, flags: flags, vendorId: b[4] & 0xFF, formFactor: b[5] & 0xFF,
    screenW: readU16(b, 6), screenH: readU16(b, 8), cornerRadiusPx: b[10] & 0xFF,
    maxAppRamKb: readU16(b, 11), maxMsgBytes: readU16(b, 13), capFlags: readU16(b, 15),
    colorDepthBits: b[17] & 0xFF, maxVectorPts: b[18] & 0xFF, watchAppVer: readU32(b, 19)
  };
  checkRange('vendor_id', f.vendorId, 1, 6);
  checkRange('form_factor', f.formFactor, 0, 2);
  checkRange('screen_w', f.screenW, 120, 4096);
  checkRange('screen_h', f.screenH, 120, 4096);
  if (f.colorDepthBits !== 1 && f.colorDepthBits !== 4 && f.colorDepthBits !== 16) fail('out_of_range_color_depth_bits');
  checkRange('max_vector_pts', f.maxVectorPts, 0, 90);
  return f;
}

function decode02(b: number[], seq: number, flags: number): NavTelemetryFrame {
  if (b.length > MAX_02_BYTES) fail('overflow_0x02', String(b.length));
  if (b.length < 31) fail('truncated_0x02', String(b.length));
  const streetLen = b[29] & 0xFF;
  if (streetLen > MAX_02_STREET || b.length !== 31 + streetLen) fail('len_mismatch_0x02', String(streetLen));
  const zf = b[28] & 0xFF;
  const f: NavTelemetryFrame = {
    msgType: 0x02, seq: seq, flags: flags, tripId: readU16(b, 4), tsDeltaMs: readU16(b, 6),
    speedKphX10: readU16(b, 8), speedLimitKph: b[10] & 0xFF, camType: b[11] & 0xFF, camDistM: readU16(b, 12),
    maneuverId: b[14] & 0xFF, roundaboutExit: b[15] & 0xFF, maneuverDistM: readU32(b, 16), etaMin: readU16(b, 20),
    totalRemHm: readU16(b, 22), headingDeg: readU16(b, 24), hapticCode: b[26] & 0xFF, nextManeuverId: b[27] & 0xFF,
    zoneFlags: zf, streetUtf8: decodeUtf8Strict(b, 30, 30 + streetLen, '0x02'),
    stateFlags: {
      navActive: Boolean(flags & 0x01), offRoute: Boolean(flags & 0x02), inTunnel: Boolean(flags & 0x04),
      arrived: Boolean(flags & 0x08), speedExceeded: Boolean(flags & 0x10), wakeScreenNow: Boolean(flags & 0x20),
      gpsWeak: Boolean(flags & 0x40), speedLimitVerified: Boolean(flags & 0x80)
    },
    zones: {
      residentialZone: Boolean(zf & 0x01), noLeftTurn: Boolean(zf & 0x02), noRightTurn: Boolean(zf & 0x04),
      noOvertaking: Boolean(zf & 0x08), oddEvenParkingBan: Boolean(zf & 0x10),
      peakHourBan: Boolean(zf & 0x20), ecoHudMode: Boolean(zf & 0x40)
    }
  };
  checkRange('cam_type', f.camType, 0, 4);
  checkRange('maneuver_id', f.maneuverId, 0, 15);
  checkRange('roundabout_exit', f.roundaboutExit, 0, 8);
  checkRange('heading_deg', f.headingDeg, 0, 359);
  checkRange('haptic_code', f.hapticCode, 0, 10);
  checkRange('next_maneuver_id', f.nextManeuverId, 0, 15);
  return f;
}

function readI8Checked(b: number[], off: number, name: string): number {
  const v = readI8(b, off);
  checkRange(name, v, -127, 127);
  return v;
}

function decode03(b: number[], seq: number, flags: number): VectorPolylineFrame {
  if (b.length > MAX_03_BYTES) fail('overflow_0x03', String(b.length));
  if (b.length < 14) fail('truncated_0x03', String(b.length));
  const scale = readU16(b, 4), dx = readI16(b, 6), dy = readI16(b, 8);
  const nR = b[10] & 0xFF, nS = b[11] & 0xFF, nP = b[12] & 0xFF;
  checkRange('scale_cm_per_unit', scale, 1, 65535);
  checkRange('route_pt_count', nR, 0, 90);
  checkRange('side_seg_count', nS, 0, 40);
  checkRange('poi_count', nP, 0, 6);
  const expected = 14 + 2 * nR + 4 * nS + 3 * nP;
  if (b.length !== expected) fail('length_mismatch_0x03', String(expected));
  let off = 13;
  const routePts: number[][] = [], sideSegs: number[][] = [], pois: number[][] = [];
  for (let i = 0; i < nR; i += 1) {
    routePts.push([readI8Checked(b, off, 'i8_route_pt'), readI8Checked(b, off + 1, 'i8_route_pt')]);
    off += 2;
  }
  for (let i = 0; i < nS; i += 1) {
    sideSegs.push([
      readI8Checked(b, off, 'i8_side_seg'), readI8Checked(b, off + 1, 'i8_side_seg'),
      readI8Checked(b, off + 2, 'i8_side_seg'), readI8Checked(b, off + 3, 'i8_side_seg')
    ]);
    off += 4;
  }
  for (let i = 0; i < nP; i += 1) {
    const pt = b[off + 2] & 0xFF;
    checkRange('poi_type', pt, 0, 4);
    pois.push([readI8Checked(b, off, 'i8_poi'), readI8Checked(b, off + 1, 'i8_poi'), pt]);
    off += 3;
  }
  return {
    msgType: 0x03, seq: seq, flags: flags, headingUpHint: Boolean(flags & 0x01),
    scaleCmPerUnit: scale, originDxM: dx, originDyM: dy, routePts: routePts, sideSegs: sideSegs, pois: pois
  };
}

function decode04(b: number[], seq: number, flags: number): MicroBitmapChunkFrame {
  if (b.length > MAX_04_BYTES) fail('overflow_0x04', String(b.length));
  if (b.length < 14) fail('truncated_0x04', String(b.length));
  const cIdx = b[7] & 0xFF, cTot = b[8] & 0xFF, w = b[9] & 0xFF, h = b[10] & 0xFF, fmt = b[11] & 0xFF;
  checkRange('chunk_total', cTot, 1, 255);
  if (cIdx >= cTot) fail('invalid_chunk_idx_0x04', String(cIdx));
  checkRange('width', w, 1, 255); checkRange('height', h, 1, 255); checkRange('fmt', fmt, 1, 3);
  const chunk: number[] = [];
  for (let i = 12; i < b.length - 1; i += 1) chunk.push(b[i] & 0xFF);
  checkRange('chunk_len', chunk.length, 1, MAX_04_CHUNK);
  return {
    msgType: 0x04, seq: seq, flags: flags, tripId: readU16(b, 4), bitmapId: b[6] & 0xFF,
    chunkIdx: cIdx, chunkTotal: cTot, width: w, height: h, fmt: fmt, chunkData: chunk
  };
}

function decode05(b: number[], seq: number, flags: number): WatchEventFrame {
  if (b.length !== 14) fail(b.length < 14 ? 'truncated_0x05' : 'overflow_0x05', String(b.length));
  const f: WatchEventFrame = {
    msgType: 0x05, seq: seq, flags: flags, tripId: readU16(b, 4), eventType: b[6] & 0xFF,
    param1: readU16(b, 7), param2: readU16(b, 9), watchBatPct: b[11] & 0xFF, rssiNeg: b[12] & 0xFF
  };
  checkRange('event_type', f.eventType, 1, 19);
  checkRange('watch_bat_pct', f.watchBatPct, 0, 100);
  return f;
}

function decode06(b: number[], seq: number, flags: number): CallAlertFrame {
  if (b.length > MAX_06_BYTES) fail('overflow_0x06', String(b.length));
  if (b.length < 9) fail('truncated_0x06', String(b.length));
  const appId = b[6] & 0xFF, callerLen = b[7] & 0xFF;
  checkRange('app_id', appId, 1, 6);
  if (callerLen > MAX_06_CALLER || b.length !== 9 + callerLen) fail('len_mismatch_0x06', String(callerLen));
  return {
    msgType: 0x06, seq: seq, flags: flags, callId: readU16(b, 4), appId: appId,
    callerUtf8: decodeUtf8Strict(b, 8, 8 + callerLen, '0x06'),
    callFlags: {
      ringingLoop: Boolean(flags & 0x01), callEndedOrAnswered: Boolean(flags & 0x02), isVideoCall: Boolean(flags & 0x04)
    }
  };
}

export function decodeUwpFrame(raw: number[]): UwpFrame {
  if (!raw || raw.length < 5) fail('truncated', raw ? String(raw.length) : '0');
  if ((raw[0] & 0xFF) !== UWP_MAGIC_V1) fail('bad_magic', String(raw[0] & 0xFF));
  const mt = raw[1] & 0xFF;
  if (mt < 0x01 || mt > 0x06) fail('invalid_msg_type', String(mt));
  if (crc8Ccitt(raw, raw.length - 1) !== (raw[raw.length - 1] & 0xFF)) fail('bad_crc8', 'mismatch');
  const seq = raw[2] & 0xFF, flags = raw[3] & 0xFF;
  if (mt === 0x01) return decode01(raw, seq, flags);
  if (mt === 0x02) return decode02(raw, seq, flags);
  if (mt === 0x03) return decode03(raw, seq, flags);
  if (mt === 0x04) return decode04(raw, seq, flags);
  if (mt === 0x05) return decode05(raw, seq, flags);
  return decode06(raw, seq, flags);
}

export function decodeBase64Frame(b64: string, maxChars?: number): UwpFrame {
  return decodeUwpFrame(decodeBase64(b64, maxChars));
}

export function buildFit5Capabilities(seq: number, supportsLandscape?: boolean): CapabilitiesInput {
  const land = supportsLandscape !== false;
  return {
    seq: seq & 0xFF, flags: 0, vendorId: 3, formFactor: 1, screenW: 408, screenH: 480,
    cornerRadiusPx: 68, maxAppRamKb: 512, maxMsgBytes: 1024, capFlags: land ? 0xF9 : 0x79,
    colorDepthBits: 16, maxVectorPts: 45, watchAppVer: 1 << 16
  };
}

export function buildRound466Capabilities(seq: number): CapabilitiesInput {
  return {
    seq: seq & 0xFF, flags: 0, vendorId: 3, formFactor: 0, screenW: 466, screenH: 466,
    cornerRadiusPx: 233, maxAppRamKb: 512, maxMsgBytes: 1024, capFlags: 0x79,
    colorDepthBits: 16, maxVectorPts: 45, watchAppVer: 1 << 16
  };
}

export function encodeDeviceCapabilities(caps: CapabilitiesInput): number[] {
  checkRange('vendor_id', caps.vendorId, 1, 6); checkRange('form_factor', caps.formFactor, 0, 2);
  checkRange('screen_w', caps.screenW, 120, 4096); checkRange('screen_h', caps.screenH, 120, 4096);
  checkRange('corner_radius_px', caps.cornerRadiusPx, 0, 255); checkRange('max_app_ram_kb', caps.maxAppRamKb, 0, 65535);
  checkRange('max_msg_bytes', caps.maxMsgBytes, 1, 65535); checkRange('cap_flags', caps.capFlags, 0, 65535);
  if (caps.colorDepthBits !== 1 && caps.colorDepthBits !== 4 && caps.colorDepthBits !== 16) fail('out_of_range_color_depth_bits');
  checkRange('max_vector_pts', caps.maxVectorPts, 0, 90);
  const out: number[] = new Array<number>(24);
  out[0] = UWP_MAGIC_V1; out[1] = 0x01; out[2] = caps.seq & 0xFF; out[3] = caps.flags & 0xFF;
  out[4] = caps.vendorId; out[5] = caps.formFactor;
  writeU16(out, 6, caps.screenW); writeU16(out, 8, caps.screenH); out[10] = caps.cornerRadiusPx & 0xFF;
  writeU16(out, 11, caps.maxAppRamKb); writeU16(out, 13, caps.maxMsgBytes); writeU16(out, 15, caps.capFlags);
  out[17] = caps.colorDepthBits; out[18] = caps.maxVectorPts; writeU32(out, 19, caps.watchAppVer >>> 0);
  out[23] = crc8Ccitt(out, 23);
  return out;
}

export function encodeWatchEvent(evt: WatchEventInput): number[] {
  checkRange('event_type', evt.eventType, 1, 19); checkRange('watch_bat_pct', evt.watchBatPct, 0, 100);
  const out: number[] = new Array<number>(14);
  out[0] = UWP_MAGIC_V1; out[1] = 0x05; out[2] = evt.seq & 0xFF; out[3] = evt.flags & 0xFF;
  writeU16(out, 4, evt.tripId & 0xFFFF); out[6] = evt.eventType;
  writeU16(out, 7, evt.param1 & 0xFFFF); writeU16(out, 9, evt.param2 & 0xFFFF);
  out[11] = evt.watchBatPct & 0xFF; out[12] = evt.rssiNeg & 0xFF;
  out[13] = crc8Ccitt(out, 13);
  return out;
}
