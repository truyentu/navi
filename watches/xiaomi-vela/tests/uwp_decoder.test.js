'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');
var cp = require('node:child_process');

var decoder = require('../shared/uwp_decoder.js');

var REPO_ROOT = path.resolve(__dirname, '..', '..', '..');
var VALID_DIR = path.join(REPO_ROOT, 'contracts', 'uwp-nav-v1', 'fixtures', 'valid');
var INVALID_DIR = path.join(REPO_ROOT, 'contracts', 'uwp-nav-v1', 'fixtures', 'invalid');
var MOCK_PHONE = path.join(REPO_ROOT, 'sim-mock', 'navi-mock-phone', 'mock_phone.py');

function withCrc(arr) {
  var body = Uint8Array.from(arr);
  var out = new Uint8Array(body.length + 1);
  out.set(body);
  out[body.length] = decoder.crc8Ccitt(body);
  return out;
}

test('crc8Ccitt matches canonical 123456789 -> 0xF4 vector', function () {
  var input = Uint8Array.from(Buffer.from('123456789', 'ascii'));
  assert.equal(decoder.crc8Ccitt(input), 0xF4);
});

test('decodeUwpFrame decodes all 7 valid contract fixtures accurately', function () {
  var files = fs.readdirSync(VALID_DIR).filter(function (f) { return f.endsWith('.bin'); }).sort();
  assert.ok(files.length >= 7, 'Expected >= 7 valid fixtures');

  var byName = {};
  files.forEach(function (name) {
    var raw = new Uint8Array(fs.readFileSync(path.join(VALID_DIR, name)));
    byName[name] = decoder.decodeUwpFrame(raw);
  });

  var cap = byName['0x01_device_capabilities_band9.bin'];
  assert.equal(cap.msgType, 0x01);
  assert.equal(cap.vendorId, 1);
  assert.equal(cap.formFactor, 2);
  assert.equal(cap.screenW, 192);
  assert.equal(cap.screenH, 490);
  assert.equal(cap.capFlags, 250);
  assert.equal(cap.watchAppVer, 1 << 16);

  var navMax = byName['0x02_nav_telemetry_vn_max64.bin'];
  assert.equal(navMax.msgType, 0x02);
  assert.equal(navMax.tripId, 1024);
  assert.equal(navMax.speedKphX10, 455);
  assert.equal(navMax.speedLimitKph, 50);
  assert.equal(navMax.camType, 2);
  assert.equal(navMax.maneuverId, 3);
  assert.equal(navMax.headingDeg, 275);
  assert.equal(navMax.hapticCode, 5);
  assert.equal(navMax.zoneFlags, 81);
  assert.equal(navMax.streetUtf8, '189/11 Hoàng Cầm, Thủ Đức');
  assert.equal(navMax.stateFlags.navActive, true);
  assert.equal(navMax.stateFlags.wakeScreenNow, true);
  assert.equal(navMax.stateFlags.speedLimitVerified, true);

  var navEco = byName['0x02_nav_telemetry_eco_turn.bin'];
  assert.equal(navEco.zoneFlags, 65);
  assert.equal(navEco.zones.ecoHudMode, true);
  assert.equal(navEco.zones.residentialZone, true);
  assert.equal(navEco.streetUtf8, 'QL.4D Lào Cai');

  var vec = byName['0x03_vector_polyline_frame.bin'];
  assert.equal(vec.msgType, 0x03);
  assert.equal(vec.originDxM, -12);
  assert.equal(vec.originDyM, 34);
  assert.equal(vec.routePts.length, 45);
  assert.equal(vec.sideSegs.length, 25);
  assert.equal(vec.pois.length, 4);

  var bmp = byName['0x04_micro_bitmap_chunk.bin'];
  assert.equal(bmp.msgType, 0x04);
  assert.equal(bmp.bitmapId, 3);
  assert.equal(bmp.chunkIdx, 0);
  assert.equal(bmp.chunkTotal, 3);
  assert.equal(bmp.width, 176);
  assert.equal(bmp.height, 200);
  assert.equal(bmp.chunkData.length, 680);

  var evt = byName['0x05_watch_event_map_render_err.bin'];
  assert.equal(evt.msgType, 0x05);
  assert.equal(evt.eventType, 19);
  assert.equal(evt.param1, 5000);
  assert.equal(evt.watchBatPct, 74);

  var call = byName['0x06_call_alert_zalo_max56.bin'];
  assert.equal(call.msgType, 0x06);
  assert.equal(call.callId, 77);
  assert.equal(call.appId, 1);
  assert.equal(call.callFlags.ringingLoop, true);
  assert.equal(call.callerUtf8, 'Trần Thị Thu Hà - Giao hàng Quận 1 (VN)');
});

test('decodeUwpFrame rejects all 9 invalid contract fixtures', function () {
  var expected = {
    'bad_magic_0xa2.bin': /bad_magic/,
    'bad_crc8_0x02.bin': /bad_crc8/,
    'invalid_msg_type_0x07.bin': /invalid_msg_type/,
    'overflow_0x02_65b.bin': /overflow/,
    'overflow_0x06_57b.bin': /overflow/,
    'overflow_0x04_694b.bin': /overflow/,
    'overflow_0x03_601b.bin': /overflow/,
    'truncated_0x01_23b.bin': /truncated/,
    'invalid_utf8_0x02.bin': /invalid_utf8/
  };
  var files = fs.readdirSync(INVALID_DIR).filter(function (f) { return f.endsWith('.bin'); }).sort();
  assert.ok(files.length >= 9);
  files.forEach(function (name) {
    var raw = new Uint8Array(fs.readFileSync(path.join(INVALID_DIR, name)));
    assert.throws(function () {
      decoder.decodeUwpFrame(raw);
    }, expected[name] || Error, 'Expected rejection for ' + name);
  });
});

test('decodeUwpFrame rejects domain range and malformed UTF-8 violations', function () {
  // Out-of-range heading_deg = 360 in 0x02
  var badHeading = withCrc([
    0xA1, 0x02, 1, 1,
    1, 0, 0xE8, 3, 100, 0, 50, 0, 0, 0, 1, 0, 100, 0, 0, 0, 5, 0, 10, 0, 0x68, 0x01, 0, 0, 0, 0
  ]);
  assert.throws(function () { decoder.decodeUwpFrame(badHeading); }, /heading_deg/);

  // i8 = -128 in 0x03 route point
  var badI8 = withCrc([0xA1, 0x03, 1, 0, 150, 0, 0, 0, 0, 0, 1, 0, 0, 0x80, 0x00]);
  assert.throws(function () { decoder.decodeUwpFrame(badI8); }, /route_pt/);

  // chunk_idx >= chunk_total in 0x04
  var badChunkIdx = withCrc([0xA1, 0x04, 1, 0, 1, 0, 1, 2, 2, 176, 200, 2, 0x00]);
  assert.throws(function () { decoder.decodeUwpFrame(badChunkIdx); }, /chunk_idx/);

  // Invalid UTF-8 in 0x06 caller_utf8
  var badCaller = withCrc([0xA1, 0x06, 1, 1, 1, 0, 1, 2, 0xFF, 0xFE]);
  assert.throws(function () { decoder.decodeUwpFrame(badCaller); }, /invalid_utf8/);

  // Malformed Base64 padding & valid ArrayBuffer transport support
  assert.throws(function () { decoder.decodeBase64String('AA=A'); }, /invalid_base64/);
  var goldenEvt = fs.readFileSync(path.join(VALID_DIR, '0x05_watch_event_map_render_err.bin'));
  var ab = goldenEvt.buffer.slice(goldenEvt.byteOffset, goldenEvt.byteOffset + goldenEvt.byteLength);
  assert.equal(decoder.decodeFromTransport(ab).eventType, 19);
});

test('encodeDeviceCapabilities & encodeWatchEvent match golden fixtures byte-for-byte', function () {
  var goldenCap = new Uint8Array(fs.readFileSync(path.join(VALID_DIR, '0x01_device_capabilities_band9.bin')));
  var encodedCap = decoder.encodeDeviceCapabilities({
    seq: 1, flags: 0, vendorId: 1, formFactor: 2, screenW: 192, screenH: 490,
    cornerRadiusPx: 0, maxAppRamKb: 256, maxMsgBytes: 940, capFlags: 250,
    colorDepthBits: 16, maxVectorPts: 0, watchAppVer: 1 << 16
  });
  assert.deepEqual(Array.from(encodedCap), Array.from(goldenCap));

  var goldenEvt = new Uint8Array(fs.readFileSync(path.join(VALID_DIR, '0x05_watch_event_map_render_err.bin')));
  var encodedEvt = decoder.encodeWatchEvent({
    seq: 9, flags: 0, tripId: 1024, eventType: 19, param1: 5000, param2: 1, watchBatPct: 74, rssiNeg: 62
  });
  assert.deepEqual(Array.from(encodedEvt), Array.from(goldenEvt));
});

test('replays live mock_phone.py --mode trip --encoding RAW_BINARY stream', function () {
  var out = cp.execFileSync('python', [MOCK_PHONE, '--mode', 'trip', '--encoding', 'RAW_BINARY', '--format', 'jsonl'], {
    cwd: REPO_ROOT,
    encoding: 'utf8'
  });
  var lines = out.trim().split(/\r?\n/).map(function (line) { return JSON.parse(line); });
  assert.ok(lines.length >= 6);
  var types = lines.map(function (item) {
    var decoded = decoder.decodeFromTransport(item.data, 'hex');
    return decoded.msgType;
  });
  assert.deepEqual(types, [0x01, 0x02, 0x02, 0x03, 0x04, 0x06]);
});
