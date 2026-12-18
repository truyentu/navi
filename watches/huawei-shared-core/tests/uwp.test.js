'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var fs = require('node:fs');
var path = require('node:path');
var cp = require('node:child_process');

var GEN_DIR = path.resolve(__dirname, '..', '..', 'huawei-lite-js', 'shared', 'generated');
var uwp = require(path.join(GEN_DIR, 'uwp.js'));

var REPO_ROOT = path.resolve(__dirname, '..', '..', '..');
var VALID_DIR = path.join(REPO_ROOT, 'contracts', 'uwp-nav-v1', 'fixtures', 'valid');
var INVALID_DIR = path.join(REPO_ROOT, 'contracts', 'uwp-nav-v1', 'fixtures', 'invalid');
var MOCK_PHONE = path.join(REPO_ROOT, 'sim-mock', 'navi-mock-phone', 'mock_phone.py');

function withCrc(arr) {
  var copy = arr.slice();
  copy.push(uwp.crc8Ccitt(copy));
  return copy;
}

test('crc8Ccitt matches canonical 123456789 -> 0xF4 vector', function () {
  assert.equal(uwp.crc8Ccitt(Array.from(Buffer.from('123456789', 'ascii'))), 0xF4);
});

test('decodeUwpFrame decodes all 7 valid contract fixtures cleanly', function () {
  var files = fs.readdirSync(VALID_DIR).filter(function (f) { return f.endsWith('.bin'); }).sort();
  assert.ok(files.length >= 7);
  var byName = {};
  files.forEach(function (name) {
    byName[name] = uwp.decodeUwpFrame(Array.from(fs.readFileSync(path.join(VALID_DIR, name))));
  });

  var nav = byName['0x02_nav_telemetry_vn_max64.bin'];
  assert.equal(nav.tripId, 1024);
  assert.equal(nav.speedKphX10, 455);
  assert.equal(nav.zoneFlags, 81);
  assert.equal(nav.streetUtf8, '189/11 Hoàng Cầm, Thủ Đức');
  assert.equal(nav.stateFlags.speedLimitVerified, true);

  var vec = byName['0x03_vector_polyline_frame.bin'];
  assert.equal(vec.routePts.length, 45);
  assert.equal(vec.sideSegs.length, 25);
  assert.equal(vec.pois.length, 4);

  var call = byName['0x06_call_alert_zalo_max56.bin'];
  assert.equal(call.callId, 77);
  assert.equal(call.appId, 1);
  assert.equal(call.callerUtf8, 'Trần Thị Thu Hà - Giao hàng Quận 1 (VN)');
});

test('decodeUwpFrame rejects all 9 invalid contract fixtures', function () {
  var expected = {
    'bad_magic_0xa2.bin': /bad_magic/, 'bad_crc8_0x02.bin': /bad_crc8/,
    'invalid_msg_type_0x07.bin': /invalid_msg_type/, 'overflow_0x02_65b.bin': /overflow/,
    'overflow_0x06_57b.bin': /overflow/, 'overflow_0x04_694b.bin': /overflow/,
    'overflow_0x03_601b.bin': /overflow/, 'truncated_0x01_23b.bin': /truncated/,
    'invalid_utf8_0x02.bin': /invalid_utf8/
  };
  var files = fs.readdirSync(INVALID_DIR).filter(function (f) { return f.endsWith('.bin'); }).sort();
  assert.ok(files.length >= 9);
  files.forEach(function (name) {
    var bytes = Array.from(fs.readFileSync(path.join(INVALID_DIR, name)));
    assert.throws(function () { uwp.decodeUwpFrame(bytes); }, expected[name] || Error, name);
  });
});

test('rejects domain errors, overlong/surrogate UTF-8, bad Base64, NaN maxChars & overflow', function () {
  var badHeading = withCrc([
    0xA1, 0x02, 1, 1, 1, 0, 0xE8, 3, 100, 0, 50, 0, 0, 0, 1, 0, 100, 0, 0, 0, 5, 0, 10, 0, 0x68, 0x01, 0, 0, 0, 0
  ]);
  assert.throws(function () { uwp.decodeUwpFrame(badHeading); }, /heading_deg/);

  var badI8 = withCrc([0xA1, 0x03, 1, 0, 150, 0, 0, 0, 0, 0, 1, 0, 0, 0x80, 0x00]);
  assert.throws(function () { uwp.decodeUwpFrame(badI8); }, /route_pt/);

  var badSurrogate = withCrc([0xA1, 0x06, 1, 1, 1, 0, 1, 3, 0xED, 0xA0, 0x80]);
  assert.throws(function () { uwp.decodeUwpFrame(badSurrogate); }, /invalid_utf8/);

  var badOverlong = withCrc([0xA1, 0x06, 1, 1, 1, 0, 1, 2, 0xC0, 0xAF]);
  assert.throws(function () { uwp.decodeUwpFrame(badOverlong); }, /invalid_utf8/);

  assert.throws(function () { uwp.decodeBase64('AA=A'); }, /invalid_base64/);
  assert.throws(function () { uwp.decodeBase64Frame('A'.repeat(1028), 1024); }, /base64_overflow/);
  assert.throws(function () { uwp.encodeBase64Wrap(new Array(800).fill(1), 1024); }, /base64_overflow/);
  assert.throws(function () { uwp.encodeBase64Wrap([1, 2, 3], NaN); }, /invalid_max_chars/);
});

test('encodes Watch Fit 5 (0xF9 landscape) & Round 466 (0x79) capabilities + WatchEvent BASE64_WRAP', function () {
  var fit5Dec = uwp.decodeUwpFrame(uwp.encodeDeviceCapabilities(uwp.buildFit5Capabilities(1)));
  assert.equal(fit5Dec.vendorId, 3);
  assert.equal(fit5Dec.formFactor, 1);
  assert.equal(fit5Dec.screenW, 408);
  assert.equal(fit5Dec.screenH, 480);
  assert.equal(fit5Dec.cornerRadiusPx, 68);
  assert.equal(fit5Dec.capFlags, 0xF9); // Includes CAP_LANDSCAPE_MOUNT bit 7
  assert.equal(fit5Dec.maxVectorPts, 45);

  var r466Dec = uwp.decodeUwpFrame(uwp.encodeDeviceCapabilities(uwp.buildRound466Capabilities(2)));
  assert.equal(r466Dec.formFactor, 0);
  assert.equal(r466Dec.screenW, 466);
  assert.equal(r466Dec.cornerRadiusPx, 233);
  assert.equal(r466Dec.capFlags, 0x79);

  var goldenEvt = Array.from(fs.readFileSync(path.join(VALID_DIR, '0x05_watch_event_map_render_err.bin')));
  var encEvt = uwp.encodeWatchEvent({
    seq: 9, flags: 0, tripId: 1024, eventType: 19, param1: 5000, param2: 1, watchBatPct: 74, rssiNeg: 62
  });
  assert.deepEqual(encEvt, goldenEvt);
  var b64 = uwp.encodeBase64Wrap(encEvt, 1024);
  assert.equal(uwp.decodeBase64Frame(b64, 1024).eventType, 19);
});

test('replays live mock_phone.py --mode trip --encoding BASE64_WRAP stream', function () {
  var out = cp.execFileSync('python', [MOCK_PHONE, '--mode', 'trip', '--encoding', 'BASE64_WRAP', '--format', 'jsonl'], {
    cwd: REPO_ROOT, encoding: 'utf8'
  });
  var lines = out.trim().split(/\r?\n/).map(function (l) { return JSON.parse(l); });
  assert.ok(lines.length >= 6);
  var types = lines.map(function (item) {
    assert.ok(item.data.length <= 1024);
    return uwp.decodeBase64Frame(item.data, 1024).msgType;
  });
  assert.deepEqual(types, [0x01, 0x02, 0x02, 0x03, 0x04, 0x06]);
});
