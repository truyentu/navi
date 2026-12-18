"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.UWP_MAGIC_V1 = exports.encodeBase64Wrap = exports.decodeBase64 = exports.crc8Ccitt = exports.DEFAULT_BASE64_MAX_CHARS = void 0;
exports.decodeUwpFrame = decodeUwpFrame;
exports.decodeBase64Frame = decodeBase64Frame;
exports.buildFit5Capabilities = buildFit5Capabilities;
exports.buildRound466Capabilities = buildRound466Capabilities;
exports.encodeDeviceCapabilities = encodeDeviceCapabilities;
exports.encodeWatchEvent = encodeWatchEvent;
var uwp_wire_1 = require("./uwp_wire");
Object.defineProperty(exports, "DEFAULT_BASE64_MAX_CHARS", { enumerable: true, get: function () { return uwp_wire_1.DEFAULT_BASE64_MAX_CHARS; } });
Object.defineProperty(exports, "crc8Ccitt", { enumerable: true, get: function () { return uwp_wire_1.crc8Ccitt; } });
Object.defineProperty(exports, "decodeBase64", { enumerable: true, get: function () { return uwp_wire_1.decodeBase64; } });
Object.defineProperty(exports, "encodeBase64Wrap", { enumerable: true, get: function () { return uwp_wire_1.encodeBase64Wrap; } });
exports.UWP_MAGIC_V1 = 0xA1;
var MAX_02_BYTES = 64, MAX_02_STREET = 33, MAX_03_BYTES = 600;
var MAX_04_CHUNK = 680, MAX_04_BYTES = 12 + MAX_04_CHUNK + 1;
var MAX_06_BYTES = 56, MAX_06_CALLER = 47;
function decode01(b, seq, flags) {
    if (b.length !== 24)
        (0, uwp_wire_1.fail)(b.length < 24 ? 'truncated_0x01' : 'overflow_0x01', String(b.length));
    var f = {
        msgType: 0x01, seq: seq, flags: flags, vendorId: b[4] & 0xFF, formFactor: b[5] & 0xFF,
        screenW: (0, uwp_wire_1.readU16)(b, 6), screenH: (0, uwp_wire_1.readU16)(b, 8), cornerRadiusPx: b[10] & 0xFF,
        maxAppRamKb: (0, uwp_wire_1.readU16)(b, 11), maxMsgBytes: (0, uwp_wire_1.readU16)(b, 13), capFlags: (0, uwp_wire_1.readU16)(b, 15),
        colorDepthBits: b[17] & 0xFF, maxVectorPts: b[18] & 0xFF, watchAppVer: (0, uwp_wire_1.readU32)(b, 19)
    };
    (0, uwp_wire_1.checkRange)('vendor_id', f.vendorId, 1, 6);
    (0, uwp_wire_1.checkRange)('form_factor', f.formFactor, 0, 2);
    (0, uwp_wire_1.checkRange)('screen_w', f.screenW, 120, 4096);
    (0, uwp_wire_1.checkRange)('screen_h', f.screenH, 120, 4096);
    if (f.colorDepthBits !== 1 && f.colorDepthBits !== 4 && f.colorDepthBits !== 16)
        (0, uwp_wire_1.fail)('out_of_range_color_depth_bits');
    (0, uwp_wire_1.checkRange)('max_vector_pts', f.maxVectorPts, 0, 90);
    return f;
}
function decode02(b, seq, flags) {
    if (b.length > MAX_02_BYTES)
        (0, uwp_wire_1.fail)('overflow_0x02', String(b.length));
    if (b.length < 31)
        (0, uwp_wire_1.fail)('truncated_0x02', String(b.length));
    var streetLen = b[29] & 0xFF;
    if (streetLen > MAX_02_STREET || b.length !== 31 + streetLen)
        (0, uwp_wire_1.fail)('len_mismatch_0x02', String(streetLen));
    var zf = b[28] & 0xFF;
    var f = {
        msgType: 0x02, seq: seq, flags: flags, tripId: (0, uwp_wire_1.readU16)(b, 4), tsDeltaMs: (0, uwp_wire_1.readU16)(b, 6),
        speedKphX10: (0, uwp_wire_1.readU16)(b, 8), speedLimitKph: b[10] & 0xFF, camType: b[11] & 0xFF, camDistM: (0, uwp_wire_1.readU16)(b, 12),
        maneuverId: b[14] & 0xFF, roundaboutExit: b[15] & 0xFF, maneuverDistM: (0, uwp_wire_1.readU32)(b, 16), etaMin: (0, uwp_wire_1.readU16)(b, 20),
        totalRemHm: (0, uwp_wire_1.readU16)(b, 22), headingDeg: (0, uwp_wire_1.readU16)(b, 24), hapticCode: b[26] & 0xFF, nextManeuverId: b[27] & 0xFF,
        zoneFlags: zf, streetUtf8: (0, uwp_wire_1.decodeUtf8Strict)(b, 30, 30 + streetLen, '0x02'),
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
    (0, uwp_wire_1.checkRange)('cam_type', f.camType, 0, 4);
    (0, uwp_wire_1.checkRange)('maneuver_id', f.maneuverId, 0, 15);
    (0, uwp_wire_1.checkRange)('roundabout_exit', f.roundaboutExit, 0, 8);
    (0, uwp_wire_1.checkRange)('heading_deg', f.headingDeg, 0, 359);
    (0, uwp_wire_1.checkRange)('haptic_code', f.hapticCode, 0, 10);
    (0, uwp_wire_1.checkRange)('next_maneuver_id', f.nextManeuverId, 0, 15);
    return f;
}
function readI8Checked(b, off, name) {
    var v = (0, uwp_wire_1.readI8)(b, off);
    (0, uwp_wire_1.checkRange)(name, v, -127, 127);
    return v;
}
function decode03(b, seq, flags) {
    if (b.length > MAX_03_BYTES)
        (0, uwp_wire_1.fail)('overflow_0x03', String(b.length));
    if (b.length < 14)
        (0, uwp_wire_1.fail)('truncated_0x03', String(b.length));
    var scale = (0, uwp_wire_1.readU16)(b, 4), dx = (0, uwp_wire_1.readI16)(b, 6), dy = (0, uwp_wire_1.readI16)(b, 8);
    var nR = b[10] & 0xFF, nS = b[11] & 0xFF, nP = b[12] & 0xFF;
    (0, uwp_wire_1.checkRange)('scale_cm_per_unit', scale, 1, 65535);
    (0, uwp_wire_1.checkRange)('route_pt_count', nR, 0, 90);
    (0, uwp_wire_1.checkRange)('side_seg_count', nS, 0, 40);
    (0, uwp_wire_1.checkRange)('poi_count', nP, 0, 6);
    var expected = 14 + 2 * nR + 4 * nS + 3 * nP;
    if (b.length !== expected)
        (0, uwp_wire_1.fail)('length_mismatch_0x03', String(expected));
    var off = 13;
    var routePts = [], sideSegs = [], pois = [];
    for (var i = 0; i < nR; i += 1) {
        routePts.push([readI8Checked(b, off, 'i8_route_pt'), readI8Checked(b, off + 1, 'i8_route_pt')]);
        off += 2;
    }
    for (var i = 0; i < nS; i += 1) {
        sideSegs.push([
            readI8Checked(b, off, 'i8_side_seg'), readI8Checked(b, off + 1, 'i8_side_seg'),
            readI8Checked(b, off + 2, 'i8_side_seg'), readI8Checked(b, off + 3, 'i8_side_seg')
        ]);
        off += 4;
    }
    for (var i = 0; i < nP; i += 1) {
        var pt = b[off + 2] & 0xFF;
        (0, uwp_wire_1.checkRange)('poi_type', pt, 0, 4);
        pois.push([readI8Checked(b, off, 'i8_poi'), readI8Checked(b, off + 1, 'i8_poi'), pt]);
        off += 3;
    }
    return {
        msgType: 0x03, seq: seq, flags: flags, headingUpHint: Boolean(flags & 0x01),
        scaleCmPerUnit: scale, originDxM: dx, originDyM: dy, routePts: routePts, sideSegs: sideSegs, pois: pois
    };
}
function decode04(b, seq, flags) {
    if (b.length > MAX_04_BYTES)
        (0, uwp_wire_1.fail)('overflow_0x04', String(b.length));
    if (b.length < 14)
        (0, uwp_wire_1.fail)('truncated_0x04', String(b.length));
    var cIdx = b[7] & 0xFF, cTot = b[8] & 0xFF, w = b[9] & 0xFF, h = b[10] & 0xFF, fmt = b[11] & 0xFF;
    (0, uwp_wire_1.checkRange)('chunk_total', cTot, 1, 255);
    if (cIdx >= cTot)
        (0, uwp_wire_1.fail)('invalid_chunk_idx_0x04', String(cIdx));
    (0, uwp_wire_1.checkRange)('width', w, 1, 255);
    (0, uwp_wire_1.checkRange)('height', h, 1, 255);
    (0, uwp_wire_1.checkRange)('fmt', fmt, 1, 3);
    var chunk = [];
    for (var i = 12; i < b.length - 1; i += 1)
        chunk.push(b[i] & 0xFF);
    (0, uwp_wire_1.checkRange)('chunk_len', chunk.length, 1, MAX_04_CHUNK);
    return {
        msgType: 0x04, seq: seq, flags: flags, tripId: (0, uwp_wire_1.readU16)(b, 4), bitmapId: b[6] & 0xFF,
        chunkIdx: cIdx, chunkTotal: cTot, width: w, height: h, fmt: fmt, chunkData: chunk
    };
}
function decode05(b, seq, flags) {
    if (b.length !== 14)
        (0, uwp_wire_1.fail)(b.length < 14 ? 'truncated_0x05' : 'overflow_0x05', String(b.length));
    var f = {
        msgType: 0x05, seq: seq, flags: flags, tripId: (0, uwp_wire_1.readU16)(b, 4), eventType: b[6] & 0xFF,
        param1: (0, uwp_wire_1.readU16)(b, 7), param2: (0, uwp_wire_1.readU16)(b, 9), watchBatPct: b[11] & 0xFF, rssiNeg: b[12] & 0xFF
    };
    (0, uwp_wire_1.checkRange)('event_type', f.eventType, 1, 19);
    (0, uwp_wire_1.checkRange)('watch_bat_pct', f.watchBatPct, 0, 100);
    return f;
}
function decode06(b, seq, flags) {
    if (b.length > MAX_06_BYTES)
        (0, uwp_wire_1.fail)('overflow_0x06', String(b.length));
    if (b.length < 9)
        (0, uwp_wire_1.fail)('truncated_0x06', String(b.length));
    var appId = b[6] & 0xFF, callerLen = b[7] & 0xFF;
    (0, uwp_wire_1.checkRange)('app_id', appId, 1, 6);
    if (callerLen > MAX_06_CALLER || b.length !== 9 + callerLen)
        (0, uwp_wire_1.fail)('len_mismatch_0x06', String(callerLen));
    return {
        msgType: 0x06, seq: seq, flags: flags, callId: (0, uwp_wire_1.readU16)(b, 4), appId: appId,
        callerUtf8: (0, uwp_wire_1.decodeUtf8Strict)(b, 8, 8 + callerLen, '0x06'),
        callFlags: {
            ringingLoop: Boolean(flags & 0x01), callEndedOrAnswered: Boolean(flags & 0x02), isVideoCall: Boolean(flags & 0x04)
        }
    };
}
function decodeUwpFrame(raw) {
    if (!raw || raw.length < 5)
        (0, uwp_wire_1.fail)('truncated', raw ? String(raw.length) : '0');
    if ((raw[0] & 0xFF) !== exports.UWP_MAGIC_V1)
        (0, uwp_wire_1.fail)('bad_magic', String(raw[0] & 0xFF));
    var mt = raw[1] & 0xFF;
    if (mt < 0x01 || mt > 0x06)
        (0, uwp_wire_1.fail)('invalid_msg_type', String(mt));
    if ((0, uwp_wire_1.crc8Ccitt)(raw, raw.length - 1) !== (raw[raw.length - 1] & 0xFF))
        (0, uwp_wire_1.fail)('bad_crc8', 'mismatch');
    var seq = raw[2] & 0xFF, flags = raw[3] & 0xFF;
    if (mt === 0x01)
        return decode01(raw, seq, flags);
    if (mt === 0x02)
        return decode02(raw, seq, flags);
    if (mt === 0x03)
        return decode03(raw, seq, flags);
    if (mt === 0x04)
        return decode04(raw, seq, flags);
    if (mt === 0x05)
        return decode05(raw, seq, flags);
    return decode06(raw, seq, flags);
}
function decodeBase64Frame(b64, maxChars) {
    return decodeUwpFrame((0, uwp_wire_1.decodeBase64)(b64, maxChars));
}
function buildFit5Capabilities(seq, supportsLandscape) {
    var land = supportsLandscape !== false;
    return {
        seq: seq & 0xFF, flags: 0, vendorId: 3, formFactor: 1, screenW: 408, screenH: 480,
        cornerRadiusPx: 68, maxAppRamKb: 512, maxMsgBytes: 1024, capFlags: land ? 0xF9 : 0x79,
        colorDepthBits: 16, maxVectorPts: 45, watchAppVer: 1 << 16
    };
}
function buildRound466Capabilities(seq) {
    return {
        seq: seq & 0xFF, flags: 0, vendorId: 3, formFactor: 0, screenW: 466, screenH: 466,
        cornerRadiusPx: 233, maxAppRamKb: 512, maxMsgBytes: 1024, capFlags: 0x79,
        colorDepthBits: 16, maxVectorPts: 45, watchAppVer: 1 << 16
    };
}
function encodeDeviceCapabilities(caps) {
    (0, uwp_wire_1.checkRange)('vendor_id', caps.vendorId, 1, 6);
    (0, uwp_wire_1.checkRange)('form_factor', caps.formFactor, 0, 2);
    (0, uwp_wire_1.checkRange)('screen_w', caps.screenW, 120, 4096);
    (0, uwp_wire_1.checkRange)('screen_h', caps.screenH, 120, 4096);
    (0, uwp_wire_1.checkRange)('corner_radius_px', caps.cornerRadiusPx, 0, 255);
    (0, uwp_wire_1.checkRange)('max_app_ram_kb', caps.maxAppRamKb, 0, 65535);
    (0, uwp_wire_1.checkRange)('max_msg_bytes', caps.maxMsgBytes, 1, 65535);
    (0, uwp_wire_1.checkRange)('cap_flags', caps.capFlags, 0, 65535);
    if (caps.colorDepthBits !== 1 && caps.colorDepthBits !== 4 && caps.colorDepthBits !== 16)
        (0, uwp_wire_1.fail)('out_of_range_color_depth_bits');
    (0, uwp_wire_1.checkRange)('max_vector_pts', caps.maxVectorPts, 0, 90);
    var out = new Array(24);
    out[0] = exports.UWP_MAGIC_V1;
    out[1] = 0x01;
    out[2] = caps.seq & 0xFF;
    out[3] = caps.flags & 0xFF;
    out[4] = caps.vendorId;
    out[5] = caps.formFactor;
    (0, uwp_wire_1.writeU16)(out, 6, caps.screenW);
    (0, uwp_wire_1.writeU16)(out, 8, caps.screenH);
    out[10] = caps.cornerRadiusPx & 0xFF;
    (0, uwp_wire_1.writeU16)(out, 11, caps.maxAppRamKb);
    (0, uwp_wire_1.writeU16)(out, 13, caps.maxMsgBytes);
    (0, uwp_wire_1.writeU16)(out, 15, caps.capFlags);
    out[17] = caps.colorDepthBits;
    out[18] = caps.maxVectorPts;
    (0, uwp_wire_1.writeU32)(out, 19, caps.watchAppVer >>> 0);
    out[23] = (0, uwp_wire_1.crc8Ccitt)(out, 23);
    return out;
}
function encodeWatchEvent(evt) {
    (0, uwp_wire_1.checkRange)('event_type', evt.eventType, 1, 19);
    (0, uwp_wire_1.checkRange)('watch_bat_pct', evt.watchBatPct, 0, 100);
    var out = new Array(14);
    out[0] = exports.UWP_MAGIC_V1;
    out[1] = 0x05;
    out[2] = evt.seq & 0xFF;
    out[3] = evt.flags & 0xFF;
    (0, uwp_wire_1.writeU16)(out, 4, evt.tripId & 0xFFFF);
    out[6] = evt.eventType;
    (0, uwp_wire_1.writeU16)(out, 7, evt.param1 & 0xFFFF);
    (0, uwp_wire_1.writeU16)(out, 9, evt.param2 & 0xFFFF);
    out[11] = evt.watchBatPct & 0xFF;
    out[12] = evt.rssiNeg & 0xFF;
    out[13] = (0, uwp_wire_1.crc8Ccitt)(out, 13);
    return out;
}
