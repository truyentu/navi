'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');
var crypto = require('node:crypto');
var fs = require('node:fs');
var path = require('node:path');
var cp = require('node:child_process');

var navPageMod = require('../shared/pages/nav_page.js');
var uwpMod = require('../shared/generated/uwp.js');
var hlp = require('./test_helpers.js');

var LITE_ROOT = path.resolve(__dirname, '..');
var REPO_ROOT = path.resolve(LITE_ROOT, '..', '..');
var MOCK_PHONE = path.join(REPO_ROOT, 'sim-mock', 'navi-mock-phone', 'mock_phone.py');
var VERIFY_SCRIPT = path.join(LITE_ROOT, 'scripts', 'verify-es5.mjs');
var SHA_MANIFEST = path.join(REPO_ROOT, 'watches', 'WATCH_ARTIFACTS_SHA256.txt');

function makeSoakHarness(getNowFn) {
  var sent = [];
  var receiver = null;
  var drawCalls = 0;
  var vibCount = 0;
  var timers = hlp.makeVirtualTimers(getNowFn);
  var ctx = {
    fillStyle: '', strokeStyle: '', lineWidth: 1,
    fillRect: function () { drawCalls += 1; },
    beginPath: function () {}, moveTo: function () {}, lineTo: function () {},
    closePath: function () {}, arc: function () {}, stroke: function () {}, fill: function () {}
  };
  var platform = {
    p2pClient: {
      setPeerPkgName: function () {},
      setPeerFingerPrint: function () {},
      registerReceiver: function (cb) { receiver = cb; if (cb && cb.onSuccess) cb.onSuccess(); },
      unregisterReceiver: function () { receiver = null; },
      send: function (msg, cb) { sent.push(msg.data || msg); if (cb && cb.onSendResult) cb.onSendResult({ code: 207 }); }
    },
    vibrator: { vibrate: function () { vibCount += 1; } },
    brightness: { setKeepScreenOn: function () {}, setValue: function () {} }
  };
  return {
    sent: sent,
    timers: timers,
    platform: platform,
    refs: { navCanvas: { getContext: function () { return ctx; } } },
    getDrawCalls: function () { return drawCalls; },
    getVibCount: function () { return vibCount; },
    deliver: function (b64) { if (receiver && receiver.onReceiveMessage) receiver.onReceiveMessage({ data: b64 }); }
  };
}

function buildNav02B64(seq, distM, street) {
  var sBytes = Buffer.from(street, 'utf8');
  var b = [
    0xA1, 0x02, seq & 0xFF, 0x81,
    20, 0, 232, 3, 144, 1, 50, 0, 0, 0, 1, 0,
    distM & 0xFF, (distM >>> 8) & 0xFF, (distM >>> 16) & 0xFF, (distM >>> 24) & 0xFF,
    18, 0, 60, 0, 90, 0, 0, 3, 0, sBytes.length
  ];
  for (var i = 0; i < sBytes.length; i += 1) b.push(sBytes[i]);
  b.push(uwpMod.crc8Ccitt(b, b.length));
  return uwpMod.encodeBase64Wrap(b, 1024);
}

function buildVec03B64(seq, ptCount) {
  var b = [0xA1, 0x03, seq & 0xFF, 0x01, 150, 0, 0, 0, 0, 0, ptCount, 1, 1];
  for (var i = 0; i < ptCount; i += 1) {
    var x = (-90 + i * 4) & 0xFF;
    var y = (90 - i * 4) & 0xFF;
    b.push(x, y);
  }
  b.push((-20) & 0xFF, 0, 20, 0);
  b.push(10, (-10) & 0xFF, 2);
  b.push(uwpMod.crc8Ccitt(b, b.length));
  return uwpMod.encodeBase64Wrap(b, 1024);
}

test('full-stack Watch Fit 5 page replays mock_phone.py --mode trip --encoding BASE64_WRAP', function () {
  var now = 10000;
  var h = makeSoakHarness(function () { return now; });
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    platform: h.platform, timers: h.timers, nowFn: function () { return now; }
  });
  page.$refs = h.refs;
  page.onInit();
  page.runDeferredBoot();

  var raw = cp.execFileSync(hlp.resolvePythonBin(), [MOCK_PHONE, '--mode', 'trip', '--encoding', 'BASE64_WRAP', '--format', 'jsonl'], {
    cwd: REPO_ROOT, encoding: 'utf8'
  });
  raw.trim().split(/\r?\n/).forEach(function (line) {
    now += 1000;
    h.deliver(JSON.parse(line).data);
    h.timers.flushDue(now);
  });

  assert.equal(page.phase, 'NAVIGATING');
  assert.equal(page.streetText, '189/11 Hoàng Cầm, Thủ Đức');
  assert.ok(page.zoneBadge.indexOf('đèn đỏ') >= 0);
  assert.equal(page.callVisible, true);
  assert.equal(page.callAppName, 'Zalo');
  assert.equal(page.callCaller, 'Trần Thị Thu Hà');
  assert.ok(h.getDrawCalls() >= 1);
  page.onDestroy();
  assert.equal(h.timers.activeTimeouts(), 0);
  assert.equal(h.timers.activeIntervals(), 0);
});

test('R3 soak: 8h Idle + 60-min 1Hz Vector Nav with haptic/CallAlert leaks 0 timers & stays <= 1Hz', function () {
  var now = 50000;
  var h = makeSoakHarness(function () { return now; });
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    platform: h.platform, timers: h.timers, nowFn: function () { return now; }
  });
  page.$refs = h.refs;
  page.onInit();
  page.runDeferredBoot();
  var sentAtBoot = h.sent.length; // Only initial 0x01 caps

  // 8-hour Idle silence: 480 1-minute ticks -> 0 spurious TX, 0 canvas draws, 0 leaked timeouts
  for (var m = 0; m < 480; m += 1) {
    now += 60000;
    page.runTick(now);
    h.timers.flushDue(now);
  }
  assert.equal(h.sent.length, sentAtBoot);
  assert.equal(h.getDrawCalls(), 0);
  assert.equal(page.phase, 'IDLE');
  assert.equal(h.timers.activeTimeouts(), 0);
  assert.equal(h.timers.activeIntervals(), 1);

  // 60-min 1 Hz navigation (3,600s) on ONE continuous trip_id=20 with 8 streets (caps steps at 6),
  // 45-pt 0x03 + 4 Hz ticks + real nav haptic code 5 (15s cooldown -> ~240 bursts) & 0x06 CallAlert
  var vecPayload = buildVec03B64(1, 45);
  var streets = [
    'Xa lộ Hà Nội 1', 'Xa lộ Hà Nội 2', 'Điện Biên Phủ', 'Nguyễn Thị Minh Khai',
    'Lê Duẩn', 'Đồng Khởi', 'Tôn Đức Thắng', 'Võ Văn Kiệt'
  ];
  var navPayloads = [];
  for (var si = 0; si < streets.length; si += 1) {
    var hCode = (si % 3 === 1) ? 5 : 0;
    navPayloads.push(hlp.encodeNav02B64(si + 1, 350 - si * 10, 0x81, hCode, streets[si], 20));
  }
  var callRingB64 = hlp.encodeCall06B64(9, 77, 0x01, 'Trần Thu Hà');
  var callEndB64 = hlp.encodeCall06B64(10, 77, 0x02, 'Trần Thu Hà');
  for (var sec = 0; sec < 3600; sec += 1) {
    now += 250;
    h.deliver(navPayloads[sec % navPayloads.length]);
    h.deliver(vecPayload);
    if (sec === 600 || sec === 1800) h.deliver(callRingB64);
    if (sec === 605 || sec === 1805) h.deliver(callEndB64);
    h.timers.flushDue(now);
    for (var sub = 1; sub <= 3; sub += 1) {
      now += 250;
      page.runTick(now);
      h.timers.flushDue(now);
    }
  }
  now += 1000;
  h.timers.flushDue(now);

  assert.equal(page.phase, 'NAVIGATING');
  assert.equal(page.watchStyle, 'MAP_VISUAL');
  assert.equal(page.callVisible, false);
  assert.equal(page.steps.length, 6, 'continuous 8-street trip must saturate and cap steps at MAX_STEPS=6');
  assert.ok(h.getVibCount() >= 400, 'nav haptic code 5 (15s cooldown) + CallAlert must fire >=400 pulses, got ' + h.getVibCount());
  assert.equal(h.sent.length, sentAtBoot); // Zero spurious TX or drought errors
  assert.ok(h.getDrawCalls() > 0 && h.getDrawCalls() <= 3601, 'canvas draws must stay <= 1 Hz: ' + h.getDrawCalls());
  assert.equal(h.timers.activeTimeouts(), 0, 'zero leaked timeouts after 60-min soak');
  assert.equal(h.timers.activeIntervals(), 1);
  page.onDestroy();
  assert.equal(h.timers.activeTimeouts(), 0);
  assert.equal(h.timers.activeIntervals(), 0);
});

test('verify-es5.mjs passes acorn --ecma5 on ALL .js files in watches/huawei-lite-js/ and catches negative violations', function () {
  var raw = cp.execFileSync(process.execPath, [VERIFY_SCRIPT], { cwd: LITE_ROOT, encoding: 'utf8' });
  var rep = JSON.parse(raw);
  assert.equal(rep.ok, true);
  assert.ok(rep.jsCount >= 14);
  rep.jsFiles.forEach(function (f) {
    assert.equal(f.ecma5, 'PASS');
    assert.ok(f.bytes < 49152, f.file + ' exceeds 48 KB');
    assert.ok(f.lines <= 300, f.file + ' exceeds 300L');
  });

  var negRaw = cp.execFileSync(process.execPath, [VERIFY_SCRIPT, '--self-test-negatives'], {
    cwd: LITE_ROOT, encoding: 'utf8'
  });
  var neg = JSON.parse(negRaw);
  assert.equal(neg.ok, true);
  assert.ok(neg.rejectedCount >= 14);
});

test('deterministic unsigned DevEco 3.1 bundles match WATCH_ARTIFACTS_SHA256.txt and exclude M14 .ets/.mc', function () {
  var shaText = fs.readFileSync(SHA_MANIFEST, 'utf8');
  var targets = [
    { rel: 'watches/huawei-lite-js/dist/entry-rect-408x480-unsigned-bundle.zip', win: '408*480' },
    { rel: 'watches/huawei-lite-js/dist/entry-round-466x466-unsigned-bundle.zip', win: '466*466' }
  ];
  var py = [
    'import json, sys, zipfile',
    'with zipfile.ZipFile(sys.argv[1]) as z:',
    '    infos = z.infolist()',
    '    names = sorted(i.filename for i in infos)',
    '    sys_set = sorted(set(i.create_system for i in infos))',
    '    ver_set = sorted(set(i.create_version for i in infos))',
    '    ext_set = sorted(set(i.extract_version for i in infos))',
    '    cmp_set = sorted(set(i.compress_type for i in infos))',
    '    dt_set = [list(d) for d in sorted(set(i.date_time for i in infos))]',
    '    cfg = json.loads(z.read("src/main/config.json").decode("utf-8"))',
    '    print(json.dumps({"names": names, "sys": sys_set, "ver": ver_set, "ext": ext_set, "cmp": cmp_set, "dt": dt_set, "compat": cfg["app"]["apiVersion"]["compatible"], "win": cfg["module"]["distroFilter"]["screenWindow"]["value"]}))'
  ].join('\n');

  targets.forEach(function (t) {
    var full = path.join(REPO_ROOT, t.rel);
    assert.ok(fs.existsSync(full), 'Missing bundle ' + t.rel);
    var actualHash = crypto.createHash('sha256').update(fs.readFileSync(full)).digest('hex');
    assert.ok(shaText.indexOf(actualHash + '  ' + t.rel) >= 0, 'SHA-256 mismatch in manifest for ' + t.rel);

    var info = JSON.parse(cp.execFileSync(hlp.resolvePythonBin(), ['-c', py, full], { encoding: 'utf8' }));
    assert.equal(info.compat, 6);
    assert.deepEqual(info.win, [t.win]);
    assert.deepEqual(info.sys, [3], 'ZipInfo create_system must be pinned to 3 across OSes');
    assert.deepEqual(info.ver, [20], 'ZipInfo create_version must be pinned to 20 across OSes');
    assert.deepEqual(info.ext, [20], 'ZipInfo extract_version must be pinned to 20 across OSes');
    assert.deepEqual(info.cmp, [0], 'ZIP_STORED avoids zlib vs zlib-ng cross-OS SHA-256 drift');
    assert.deepEqual(info.dt, [[2026, 12, 18, 0, 0, 0]]);
    assert.ok(info.names.indexOf('src/main/js/default/pages/index/index.hml') >= 0);
    assert.ok(info.names.indexOf('src/main/js/default/shared/generated/fsm.js') >= 0);
    assert.ok(info.names.indexOf('src/main/js/default/shared/tokens/tokens_es5.js') >= 0);
    info.names.forEach(function (n) {
      assert.equal(/\.(ets|mc)$/.test(n), false, 'Forbidden M14 artifact in bundle: ' + n);
    });
  });
});
