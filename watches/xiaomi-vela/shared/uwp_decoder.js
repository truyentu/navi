'use strict';
// UWP-NAV v1 wire decoder/encoder for Xiaomi Vela (contracts/uwp-nav-v1/schema.json).

var UWP_MAGIC_V1 = 0xA1;
var MAX_02_BYTES = 64, MAX_02_STREET = 33, MAX_03_BYTES = 600;
var MAX_04_CHUNK = 680, MAX_04_BYTES = 12 + MAX_04_CHUNK + 1;
var MAX_06_BYTES = 56, MAX_06_CALLER = 47;

function fail(code, detail) { throw new Error(detail ? code + ': ' + detail : code); }

function checkRange(name, val, lo, hi) {
  if (typeof val !== 'number' || val < lo || val > hi || Math.floor(val) !== val) {
    fail('out_of_range_' + name, val + ' not in [' + lo + ',' + hi + ']');
  }
}

function readU16(b, off) { return b[off] | (b[off + 1] << 8); }
function readI16(b, off) { var v = readU16(b, off); return v >= 0x8000 ? v - 0x10000 : v; }
function readU32(b, off) { return (b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24)) >>> 0; }
function readI8(b, off) { var v = b[off]; return v >= 128 ? v - 256 : v; }
function writeU16(b, off, v) { b[off] = v & 0xFF; b[off + 1] = (v >>> 8) & 0xFF; }
function writeU32(b, off, v) {
  b[off] = v & 0xFF; b[off + 1] = (v >>> 8) & 0xFF;
  b[off + 2] = (v >>> 16) & 0xFF; b[off + 3] = (v >>> 24) & 0xFF;
}

function crc8Ccitt(bytes, length) {
  var end = typeof length === 'number' ? length : bytes.length;
  var crc = 0x00;
  for (var i = 0; i < end; i += 1) {
    crc ^= bytes[i] & 0xFF;
    for (var bit = 0; bit < 8; bit += 1) {
      crc = (crc & 0x80) ? (((crc << 1) ^ 0x07) & 0xFF) : ((crc << 1) & 0xFF);
    }
  }
  return crc;
}

function decodeUtf8Strict(bytes, start, end, label) {
  var out = '', i = start;
  while (i < end) {
    var b0 = bytes[i];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0); i += 1;
    } else if (b0 >= 0xC2 && b0 <= 0xDF) {
      if (i + 1 >= end || (bytes[i + 1] & 0xC0) !== 0x80) fail('invalid_utf8', label);
      out += String.fromCharCode(((b0 & 0x1F) << 6) | (bytes[i + 1] & 0x3F));
      i += 2;
    } else if (b0 >= 0xE0 && b0 <= 0xEF) {
      if (i + 2 >= end) fail('invalid_utf8', label);
      var c1 = bytes[i + 1], c2 = bytes[i + 2];
      if ((c1 & 0xC0) !== 0x80 || (c2 & 0xC0) !== 0x80) fail('invalid_utf8', label);
      if ((b0 === 0xE0 && c1 < 0xA0) || (b0 === 0xED && c1 >= 0xA0)) fail('invalid_utf8', label);
      out += String.fromCharCode(((b0 & 0x0F) << 12) | ((c1 & 0x3F) << 6) | (c2 & 0x3F));
      i += 3;
    } else if (b0 >= 0xF0 && b0 <= 0xF4) {
      if (i + 3 >= end) fail('invalid_utf8', label);
      var d1 = bytes[i + 1], d2 = bytes[i + 2], d3 = bytes[i + 3];
      if ((d1 & 0xC0) !== 0x80 || (d2 & 0xC0) !== 0x80 || (d3 & 0xC0) !== 0x80) fail('invalid_utf8', label);
      if ((b0 === 0xF0 && d1 < 0x90) || (b0 === 0xF4 && d1 > 0x8F)) fail('invalid_utf8', label);
      var cp = (((b0 & 0x07) << 18) | ((d1 & 0x3F) << 12) | ((d2 & 0x3F) << 6) | (d3 & 0x3F)) - 0x10000;
      out += String.fromCharCode(0xD800 | (cp >> 10), 0xDC00 | (cp & 0x3FF));
      i += 4;
    } else {
      fail('invalid_utf8', label);
    }
  }
  return out;
}

function toBytes(input) {
  if (input instanceof Uint8Array) return input;
  if (Array.isArray(input)) return Uint8Array.from(input);
  if (typeof ArrayBuffer !== 'undefined' && input instanceof ArrayBuffer) return new Uint8Array(input);
  fail('invalid_input', 'expected Uint8Array, ArrayBuffer, or byte array');
}

function decodeHexString(hex) {
  var clean = String(hex || '').trim();
  if (clean.length === 0 || clean.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(clean)) fail('invalid_hex', 'malformed hex');
  var out = new Uint8Array(clean.length / 2);
  for (var i = 0; i < out.length; i += 1) out[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  return out;
}

function decodeBase64String(b64) {
  var alpha = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  var clean = String(b64 || '').replace(/\s+/g, '');
  if (clean.length === 0 || clean.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(clean)) {
    fail('invalid_base64', 'malformed base64');
  }
  var out = [];
  for (var i = 0; i < clean.length; i += 4) {
    var a = alpha.indexOf(clean[i]), b = alpha.indexOf(clean[i + 1]);
    var c = clean[i + 2] === '=' ? -1 : alpha.indexOf(clean[i + 2]);
    var d = clean[i + 3] === '=' ? -1 : alpha.indexOf(clean[i + 3]);
    if (c < 0 && d >= 0) fail('invalid_base64', 'bad padding');
    out.push((a << 2) | (b >> 4));
    if (c >= 0) out.push(((b & 15) << 4) | (c >> 2));
    if (d >= 0) out.push(((c & 3) << 6) | d);
  }
  return Uint8Array.from(out);
}

function decode01(b, seq, flags) {
  if (b.length !== 24) fail(b.length < 24 ? 'truncated_0x01' : 'overflow_0x01', b.length + 'B');
  var f = {
    msgType: 0x01, seq: seq, flags: flags, vendorId: b[4], formFactor: b[5],
    screenW: readU16(b, 6), screenH: readU16(b, 8), cornerRadiusPx: b[10],
    maxAppRamKb: readU16(b, 11), maxMsgBytes: readU16(b, 13), capFlags: readU16(b, 15),
    colorDepthBits: b[17], maxVectorPts: b[18], watchAppVer: readU32(b, 19)
  };
  checkRange('vendor_id', f.vendorId, 1, 6); checkRange('form_factor', f.formFactor, 0, 2);
  checkRange('screen_w', f.screenW, 120, 4096); checkRange('screen_h', f.screenH, 120, 4096);
  if (f.colorDepthBits !== 1 && f.colorDepthBits !== 4 && f.colorDepthBits !== 16) fail('out_of_range_color_depth_bits');
  checkRange('max_vector_pts', f.maxVectorPts, 0, 90);
  return f;
}

function decode02(b, seq, flags) {
  if (b.length > MAX_02_BYTES) fail('overflow_0x02', b.length + 'B');
  if (b.length < 31) fail('truncated_0x02', b.length + 'B');
  var streetLen = b[29];
  if (streetLen > MAX_02_STREET || b.length !== 31 + streetLen) fail('len_mismatch_0x02', streetLen + '/' + b.length);
  var zf = b[28];
  var f = {
    msgType: 0x02, seq: seq, flags: flags, tripId: readU16(b, 4), tsDeltaMs: readU16(b, 6),
    speedKphX10: readU16(b, 8), speedLimitKph: b[10], camType: b[11], camDistM: readU16(b, 12),
    maneuverId: b[14], roundaboutExit: b[15], maneuverDistM: readU32(b, 16), etaMin: readU16(b, 20),
    totalRemHm: readU16(b, 22), headingDeg: readU16(b, 24), hapticCode: b[26], nextManeuverId: b[27],
    zoneFlags: zf, streetUtf8: decodeUtf8Strict(b, 30, 30 + streetLen, '0x02 street_utf8'),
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
  checkRange('cam_type', f.camType, 0, 4); checkRange('maneuver_id', f.maneuverId, 0, 15);
  checkRange('roundabout_exit', f.roundaboutExit, 0, 8); checkRange('heading_deg', f.headingDeg, 0, 359);
  checkRange('haptic_code', f.hapticCode, 0, 10); checkRange('next_maneuver_id', f.nextManeuverId, 0, 15);
  return f;
}

function decode03(b, seq, flags) {
  if (b.length > MAX_03_BYTES) fail('overflow_0x03', b.length + 'B');
  if (b.length < 14) fail('truncated_0x03', b.length + 'B');
  var scale = readU16(b, 4), dx = readI16(b, 6), dy = readI16(b, 8);
  var nR = b[10], nS = b[11], nP = b[12];
  checkRange('scale_cm_per_unit', scale, 1, 65535); checkRange('route_pt_count', nR, 0, 90);
  checkRange('side_seg_count', nS, 0, 40); checkRange('poi_count', nP, 0, 6);
  var expected = 14 + 2 * nR + 4 * nS + 3 * nP;
  if (b.length !== expected) fail('length_mismatch_0x03', expected + '!=' + b.length);
  var off = 13, routePts = [], sideSegs = [], pois = [], i, a, c, d, e;
  for (i = 0; i < nR; i += 1) {
    a = readI8(b, off); c = readI8(b, off + 1);
    checkRange('i8_route_pt', a, -127, 127); checkRange('i8_route_pt', c, -127, 127);
    routePts.push([a, c]); off += 2;
  }
  for (i = 0; i < nS; i += 1) {
    a = readI8(b, off); c = readI8(b, off + 1); d = readI8(b, off + 2); e = readI8(b, off + 3);
    checkRange('i8_side_seg', a, -127, 127); checkRange('i8_side_seg', c, -127, 127);
    checkRange('i8_side_seg', d, -127, 127); checkRange('i8_side_seg', e, -127, 127);
    sideSegs.push([a, c, d, e]); off += 4;
  }
  for (i = 0; i < nP; i += 1) {
    a = readI8(b, off); c = readI8(b, off + 1); d = b[off + 2];
    checkRange('i8_poi', a, -127, 127); checkRange('i8_poi', c, -127, 127); checkRange('poi_type', d, 0, 4);
    pois.push([a, c, d]); off += 3;
  }
  return {
    msgType: 0x03, seq: seq, flags: flags, headingUpHint: Boolean(flags & 0x01),
    scaleCmPerUnit: scale, originDxM: dx, originDyM: dy, routePts: routePts, sideSegs: sideSegs, pois: pois
  };
}

function decode04(b, seq, flags) {
  if (b.length > MAX_04_BYTES) fail('overflow_0x04', b.length + 'B');
  if (b.length < 14) fail('truncated_0x04', b.length + 'B');
  var cIdx = b[7], cTot = b[8], w = b[9], h = b[10], fmt = b[11];
  checkRange('chunk_total', cTot, 1, 255);
  if (cIdx >= cTot) fail('invalid_chunk_idx_0x04', cIdx + '/' + cTot);
  checkRange('width', w, 1, 255); checkRange('height', h, 1, 255); checkRange('fmt', fmt, 1, 3);
  var chunkData = b.slice(12, b.length - 1);
  checkRange('chunk_len', chunkData.length, 1, MAX_04_CHUNK);
  return {
    msgType: 0x04, seq: seq, flags: flags, tripId: readU16(b, 4), bitmapId: b[6],
    chunkIdx: cIdx, chunkTotal: cTot, width: w, height: h, fmt: fmt, chunkData: chunkData
  };
}

function decode05(b, seq, flags) {
  if (b.length !== 14) fail(b.length < 14 ? 'truncated_0x05' : 'overflow_0x05', b.length + 'B');
  var f = {
    msgType: 0x05, seq: seq, flags: flags, tripId: readU16(b, 4), eventType: b[6],
    param1: readU16(b, 7), param2: readU16(b, 9), watchBatPct: b[11], rssiNeg: b[12]
  };
  checkRange('event_type', f.eventType, 1, 19); checkRange('watch_bat_pct', f.watchBatPct, 0, 100);
  return f;
}

function decode06(b, seq, flags) {
  if (b.length > MAX_06_BYTES) fail('overflow_0x06', b.length + 'B');
  if (b.length < 9) fail('truncated_0x06', b.length + 'B');
  var appId = b[6], callerLen = b[7];
  checkRange('app_id', appId, 1, 6);
  if (callerLen > MAX_06_CALLER || b.length !== 9 + callerLen) fail('len_mismatch_0x06', callerLen + '/' + b.length);
  return {
    msgType: 0x06, seq: seq, flags: flags, callId: readU16(b, 4), appId: appId,
    callerUtf8: decodeUtf8Strict(b, 8, 8 + callerLen, '0x06 caller_utf8'),
    callFlags: {
      ringingLoop: Boolean(flags & 0x01), callEndedOrAnswered: Boolean(flags & 0x02), isVideoCall: Boolean(flags & 0x04)
    }
  };
}

function decodeUwpFrame(raw) {
  var b = toBytes(raw);
  if (b.length < 5) fail('truncated', b.length + 'B');
  if (b[0] !== UWP_MAGIC_V1) fail('bad_magic', '0x' + b[0].toString(16));
  var mt = b[1];
  if (mt < 0x01 || mt > 0x06) fail('invalid_msg_type', '0x' + mt.toString(16));
  if (crc8Ccitt(b, b.length - 1) !== b[b.length - 1]) fail('bad_crc8', 'mismatch');
  var seq = b[2], flags = b[3];
  if (mt === 0x01) return decode01(b, seq, flags);
  if (mt === 0x02) return decode02(b, seq, flags);
  if (mt === 0x03) return decode03(b, seq, flags);
  if (mt === 0x04) return decode04(b, seq, flags);
  if (mt === 0x05) return decode05(b, seq, flags);
  return decode06(b, seq, flags);
}

function decodeFromTransport(payload, mode) {
  if (payload instanceof Uint8Array || Array.isArray(payload) ||
      (typeof ArrayBuffer !== 'undefined' && payload instanceof ArrayBuffer)) {
    return decodeUwpFrame(payload);
  }
  if (typeof payload === 'string') {
    return decodeUwpFrame(mode === 'base64' ? decodeBase64String(payload) : decodeHexString(payload));
  }
  fail('invalid_transport_payload', typeof payload);
}

function encodeDeviceCapabilities(caps) {
  checkRange('vendor_id', caps.vendorId, 1, 6); checkRange('form_factor', caps.formFactor, 0, 2);
  checkRange('screen_w', caps.screenW, 120, 4096); checkRange('screen_h', caps.screenH, 120, 4096);
  checkRange('corner_radius_px', caps.cornerRadiusPx, 0, 255);
  checkRange('max_app_ram_kb', caps.maxAppRamKb, 0, 65535);
  checkRange('max_msg_bytes', caps.maxMsgBytes, 1, 65535);
  checkRange('cap_flags', caps.capFlags, 0, 65535);
  if (caps.colorDepthBits !== 1 && caps.colorDepthBits !== 4 && caps.colorDepthBits !== 16) {
    fail('out_of_range_color_depth_bits', String(caps.colorDepthBits));
  }
  checkRange('max_vector_pts', caps.maxVectorPts, 0, 90);
  var out = new Uint8Array(24);
  out[0] = UWP_MAGIC_V1; out[1] = 0x01; out[2] = (caps.seq || 0) & 0xFF; out[3] = (caps.flags || 0) & 0xFF;
  out[4] = caps.vendorId; out[5] = caps.formFactor;
  writeU16(out, 6, caps.screenW); writeU16(out, 8, caps.screenH); out[10] = caps.cornerRadiusPx & 0xFF;
  writeU16(out, 11, caps.maxAppRamKb); writeU16(out, 13, caps.maxMsgBytes); writeU16(out, 15, caps.capFlags);
  out[17] = caps.colorDepthBits; out[18] = caps.maxVectorPts; writeU32(out, 19, caps.watchAppVer >>> 0);
  out[23] = crc8Ccitt(out, 23);
  return out;
}

function encodeWatchEvent(evt) {
  checkRange('event_type', evt.eventType, 1, 19); checkRange('watch_bat_pct', evt.watchBatPct, 0, 100);
  var out = new Uint8Array(14);
  out[0] = UWP_MAGIC_V1; out[1] = 0x05; out[2] = (evt.seq || 0) & 0xFF; out[3] = (evt.flags || 0) & 0xFF;
  writeU16(out, 4, (evt.tripId || 0) & 0xFFFF); out[6] = evt.eventType;
  writeU16(out, 7, (evt.param1 || 0) & 0xFFFF); writeU16(out, 9, (evt.param2 || 0) & 0xFFFF);
  out[11] = evt.watchBatPct & 0xFF; out[12] = (evt.rssiNeg || 0) & 0xFF;
  out[13] = crc8Ccitt(out, 13);
  return out;
}

module.exports = {
  UWP_MAGIC_V1: UWP_MAGIC_V1, crc8Ccitt: crc8Ccitt, decodeUwpFrame: decodeUwpFrame,
  decodeFromTransport: decodeFromTransport, decodeHexString: decodeHexString,
  decodeBase64String: decodeBase64String, encodeDeviceCapabilities: encodeDeviceCapabilities,
  encodeWatchEvent: encodeWatchEvent
};
