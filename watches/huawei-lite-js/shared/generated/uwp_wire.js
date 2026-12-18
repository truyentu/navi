"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.DEFAULT_BASE64_MAX_CHARS = void 0;
exports.fail = fail;
exports.checkRange = checkRange;
exports.readU16 = readU16;
exports.readI16 = readI16;
exports.readU32 = readU32;
exports.readI8 = readI8;
exports.writeU16 = writeU16;
exports.writeU32 = writeU32;
exports.crc8Ccitt = crc8Ccitt;
exports.decodeUtf8Strict = decodeUtf8Strict;
exports.resolveMaxChars = resolveMaxChars;
exports.decodeBase64 = decodeBase64;
exports.encodeBase64Wrap = encodeBase64Wrap;
exports.DEFAULT_BASE64_MAX_CHARS = 1024;
var B64_ALPHA = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
function fail(code, detail) {
    throw new Error(detail ? code + ': ' + detail : code);
}
function checkRange(name, val, lo, hi) {
    if (typeof val !== 'number' || !isFinite(val) || val < lo || val > hi || Math.floor(val) !== val) {
        fail('out_of_range_' + name, String(val));
    }
}
function readU16(b, off) {
    return (b[off] & 0xFF) | ((b[off + 1] & 0xFF) << 8);
}
function readI16(b, off) {
    var v = readU16(b, off);
    return v >= 0x8000 ? v - 0x10000 : v;
}
function readU32(b, off) {
    return ((b[off] & 0xFF) | ((b[off + 1] & 0xFF) << 8) |
        ((b[off + 2] & 0xFF) << 16) | ((b[off + 3] & 0xFF) << 24)) >>> 0;
}
function readI8(b, off) {
    var v = b[off] & 0xFF;
    return v >= 128 ? v - 256 : v;
}
function writeU16(b, off, v) {
    b[off] = v & 0xFF;
    b[off + 1] = (v >>> 8) & 0xFF;
}
function writeU32(b, off, v) {
    b[off] = v & 0xFF;
    b[off + 1] = (v >>> 8) & 0xFF;
    b[off + 2] = (v >>> 16) & 0xFF;
    b[off + 3] = (v >>> 24) & 0xFF;
}
function crc8Ccitt(bytes, length) {
    var end = typeof length === 'number' && isFinite(length) ? length : bytes.length;
    var crc = 0x00;
    for (var i = 0; i < end; i += 1) {
        crc ^= bytes[i] & 0xFF;
        for (var bit = 0; bit < 8; bit += 1) {
            crc = (crc & 0x80) ? (((crc << 1) ^ 0x07) & 0xFF) : ((crc << 1) & 0xFF);
        }
    }
    return crc;
}
function decodeUtf8Strict(b, start, end, label) {
    var out = '';
    var i = start;
    while (i < end) {
        var b0 = b[i] & 0xFF;
        if (b0 < 0x80) {
            out += String.fromCharCode(b0);
            i += 1;
        }
        else if (b0 >= 0xC2 && b0 <= 0xDF) {
            if (i + 1 >= end || ((b[i + 1] & 0xC0) !== 0x80))
                fail('invalid_utf8', label);
            out += String.fromCharCode(((b0 & 0x1F) << 6) | (b[i + 1] & 0x3F));
            i += 2;
        }
        else if (b0 >= 0xE0 && b0 <= 0xEF) {
            if (i + 2 >= end)
                fail('invalid_utf8', label);
            var c1 = b[i + 1] & 0xFF;
            var c2 = b[i + 2] & 0xFF;
            if ((c1 & 0xC0) !== 0x80 || (c2 & 0xC0) !== 0x80)
                fail('invalid_utf8', label);
            if ((b0 === 0xE0 && c1 < 0xA0) || (b0 === 0xED && c1 >= 0xA0))
                fail('invalid_utf8', label);
            out += String.fromCharCode(((b0 & 0x0F) << 12) | ((c1 & 0x3F) << 6) | (c2 & 0x3F));
            i += 3;
        }
        else if (b0 >= 0xF0 && b0 <= 0xF4) {
            if (i + 3 >= end)
                fail('invalid_utf8', label);
            var d1 = b[i + 1] & 0xFF;
            var d2 = b[i + 2] & 0xFF;
            var d3 = b[i + 3] & 0xFF;
            if ((d1 & 0xC0) !== 0x80 || (d2 & 0xC0) !== 0x80 || (d3 & 0xC0) !== 0x80)
                fail('invalid_utf8', label);
            if ((b0 === 0xF0 && d1 < 0x90) || (b0 === 0xF4 && d1 > 0x8F))
                fail('invalid_utf8', label);
            var cp = (((b0 & 0x07) << 18) | ((d1 & 0x3F) << 12) | ((d2 & 0x3F) << 6) | (d3 & 0x3F)) - 0x10000;
            out += String.fromCharCode(0xD800 | (cp >> 10), 0xDC00 | (cp & 0x3FF));
            i += 4;
        }
        else {
            fail('invalid_utf8', label);
        }
    }
    return out;
}
function resolveMaxChars(maxChars) {
    if (typeof maxChars !== 'number')
        return exports.DEFAULT_BASE64_MAX_CHARS;
    if (!isFinite(maxChars) || maxChars < 0)
        fail('invalid_max_chars', String(maxChars));
    return Math.floor(maxChars);
}
function decodeBase64(raw, maxChars) {
    var cap = resolveMaxChars(maxChars);
    var clean = String(raw || '').replace(/\s+/g, '');
    if (clean.length > cap)
        fail('base64_overflow', String(clean.length));
    if (clean.length === 0 || clean.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(clean)) {
        fail('invalid_base64', 'malformed');
    }
    var out = [];
    for (var i = 0; i < clean.length; i += 4) {
        var a = B64_ALPHA.indexOf(clean.charAt(i));
        var b = B64_ALPHA.indexOf(clean.charAt(i + 1));
        var c = clean.charAt(i + 2) === '=' ? -1 : B64_ALPHA.indexOf(clean.charAt(i + 2));
        var d = clean.charAt(i + 3) === '=' ? -1 : B64_ALPHA.indexOf(clean.charAt(i + 3));
        if (c < 0 && d >= 0)
            fail('invalid_base64', 'padding');
        out.push((a << 2) | (b >> 4));
        if (c >= 0)
            out.push(((b & 15) << 4) | (c >> 2));
        if (d >= 0)
            out.push(((c & 3) << 6) | d);
    }
    return out;
}
function encodeBase64Wrap(bytes, maxChars) {
    var cap = resolveMaxChars(maxChars);
    var expectedLen = Math.ceil(bytes.length / 3) * 4;
    if (expectedLen > cap)
        fail('base64_overflow', String(expectedLen));
    var out = '';
    for (var i = 0; i < bytes.length; i += 3) {
        var b0 = bytes[i] & 0xFF;
        var has1 = i + 1 < bytes.length;
        var has2 = i + 2 < bytes.length;
        var b1 = has1 ? (bytes[i + 1] & 0xFF) : 0;
        var b2 = has2 ? (bytes[i + 2] & 0xFF) : 0;
        out += B64_ALPHA.charAt(b0 >> 2);
        out += B64_ALPHA.charAt(((b0 & 3) << 4) | (b1 >> 4));
        out += has1 ? B64_ALPHA.charAt(((b1 & 15) << 2) | (b2 >> 6)) : '=';
        out += has2 ? B64_ALPHA.charAt(b2 & 63) : '=';
    }
    return out;
}
