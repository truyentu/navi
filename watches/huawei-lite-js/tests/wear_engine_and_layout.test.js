'use strict';
// R3 regression tests: Wear Engine Lite SDK, 1-in-flight 206/207, stop() race, Fit 5 rotation, zip boot.

var test = require('node:test');
var assert = require('node:assert/strict');
var cp = require('node:child_process');
var path = require('node:path');
var vm = require('node:vm');

var ioMod = require('../shared/platform_io.js');
var bridgeMod = require('../shared/p2p_bridge.js');
var canvasMod = require('../shared/canvas_renderer.js');
var navPageMod = require('../shared/pages/nav_page.js');
var hlp = require('./test_helpers.js');

var REPO_ROOT = path.resolve(__dirname, '..', '..', '..');

test('platform_io resolves Wear Engine Message/Builder, getData(), rejects isFileType, fails closed on parseSendResultCode', function () {
  function FakeBuilder() { this.desc = ''; }
  FakeBuilder.prototype.setDescription = function (s) { this.desc = s; };
  function FakeMessage() {}
  function FakeP2pClient() { this.tag = 'sdk_p2p'; }

  var msg = ioMod.buildWearEngineMessage({ Message: FakeMessage, Builder: FakeBuilder }, 'QUFB');
  assert.ok(msg instanceof FakeMessage && msg.builder instanceof FakeBuilder);
  assert.equal(msg.builder.desc, 'QUFB');

  var fromMod = ioMod.resolvePlatform({ wearEngine: { P2pClient: FakeP2pClient, Message: FakeMessage, Builder: FakeBuilder } });
  assert.equal(fromMod.p2pClient.tag, 'sdk_p2p');
  assert.equal(fromMod.Message, FakeMessage);
  assert.equal(fromMod.Builder, FakeBuilder);

  global.P2pClient = FakeP2pClient;
  try { assert.equal(ioMod.resolvePlatform().p2pClient.tag, 'sdk_p2p'); } finally { delete global.P2pClient; }

  assert.equal(ioMod.extractIncomingBase64({ isFileType: false, getData: function () { return 'QUFB'; } }), 'QUFB');
  assert.equal(ioMod.extractIncomingBase64({ getDescription: function () { return 'QkJC'; } }), 'QkJC');
  assert.equal(ioMod.extractIncomingBase64({ builder: { description: 'Q0ND' } }), 'Q0ND');
  assert.equal(ioMod.extractIncomingBase64({ isFileType: true, name: 'x.bin', data: 'QUFB' }), null);

  assert.equal(ioMod.parseSendResultCode(207), 207);
  assert.equal(ioMod.parseSendResultCode(206), 206);
  assert.equal(ioMod.parseSendResultCode('206'), 206);
  assert.equal(ioMod.parseSendResultCode({ code: 206 }), 206);
  assert.equal(ioMod.parseSendResultCode({ data: '207' }), 207);
  assert.equal(ioMod.parseSendResultCode({}), -1);
  assert.equal(ioMod.parseSendResultCode(null), -1);
});

test('p2p_bridge preserves 1-in-flight across onSuccess->onSendResult(206/207) and guards async post-stop callbacks', function () {
  var sent = [];
  var cbs = [];
  var br = bridgeMod.createP2pBridge({
    archetype: 'RECT',
    platform: {
      p2pClient: {
        registerReceiver: function (cb) { cb.onSuccess(); },
        send: function (m, cb) { sent.push(m); cbs.push(cb); }
      }
    }
  });
  br.start();
  br.fsm.reportSpeedCam();
  assert.equal(sent.length, 1);

  cbs[0].onSuccess(); // Native submit ACK only -> MUST keep 2nd message queued
  assert.equal(sent.length, 1);
  cbs[0].onSendResult(206); // Numeric 206 failure -> drains 2nd msg, counts txFailed
  assert.equal(sent.length, 2);
  assert.equal(br.getStats().txFailed, 1);
  assert.equal(br.getStats().txFrames, 0);
  cbs[1].onSendResult(207); // Numeric 207 success
  assert.equal(br.getStats().txFrames, 1);
  br.stop();

  var deferredReg = null;
  var unregCount = 0;
  var regEvents = [];
  var br2 = bridgeMod.createP2pBridge({
    archetype: 'RECT',
    platform: {
      p2pClient: {
        registerReceiver: function (cb) { deferredReg = cb; },
        unregisterReceiver: function () { unregCount += 1; },
        send: function () {}
      }
    },
    onRegistered: function (ok) { regEvents.push(ok); }
  });
  br2.start();
  br2.stop();
  deferredReg.onSuccess();
  deferredReg.onReceiveMessage({ data: hlp.encodeNav02B64(1, 200, 0x81, 0, 'Điện Biên Phủ') });
  assert.equal(br2.getStats().receiverRegistered, false);
  assert.equal(br2.getStats().rxFrames, 0);
  assert.equal(regEvents.length, 0);
  assert.equal(unregCount, 1);

  var missingEvents = [];
  var br3 = bridgeMod.createP2pBridge({
    archetype: 'RECT',
    platform: { p2pClient: null },
    onRegistered: function (ok) { missingEvents.push(ok); }
  });
  br3.start();
  assert.deepEqual(missingEvents, [false]);
  br3.stop();
});

test('Fit 5 408*480 rotation locks physical stage, scales canvas, prevents runTick double-draw & reopens cleanly', function () {
  var now = 20000;
  var timers = hlp.makeVirtualTimers(function () { return now; });
  var draws = 0;
  var outOfBounds = 0;
  var receiver = null;
  var ctxW = 408;
  var ctxH = 480;
  var fakeCtx = {
    fillStyle: '', strokeStyle: '', lineWidth: 1,
    fillRect: function (_x, _y, w, h) { draws += 1; ctxW = w; ctxH = h; },
    beginPath: function () {}, closePath: function () {}, stroke: function () {}, fill: function () {},
    moveTo: function (x, y) { if (x < -12 || y < -12 || x > ctxW + 12 || y > ctxH + 12) outOfBounds += 1; },
    lineTo: function (x, y) { if (x < -12 || y < -12 || x > ctxW + 12 || y > ctxH + 12) outOfBounds += 1; },
    arc: function (x, y) { if (x < -12 || y < -12 || x > ctxW + 12 || y > ctxH + 12) outOfBounds += 1; }
  };
  var page = navPageMod.createLiteNavPage({
    archetype: 'RECT', screenW: 408, screenH: 480, cornerRadiusPx: 68,
    timers: timers, nowFn: function () { return now; },
    platform: {
      p2pClient: {
        registerReceiver: function (cb) { receiver = cb; cb.onSuccess(); },
        unregisterReceiver: function () {},
        send: function (_m, cb) { cb.onSendResult(207); }
      }
    }
  });
  page.onInit();
  page.onReady();
  timers.fireByDelay(200);

  receiver.onReceiveMessage({ data: hlp.encodeNav02B64(1, 220, 0x81, 0, 'Điện Biên Phủ') });
  receiver.onReceiveMessage({ data: hlp.encodeVec03B64(2, 45) });
  assert.equal(page.showCanvas, true);
  assert.equal(draws, 0);
  page.$refs = { navCanvas: { getContext: function () { return fakeCtx; } } };
  timers.fireByDelay(32);
  assert.equal(draws, 1);

  for (var r = 0; r < 4; r += 1) {
    now += 1000;
    receiver.onReceiveMessage({ data: hlp.encodeVec03B64(3 + r, 45) });
    page.onRotateScreen();
    assert.equal(page.stageW, 408);
    assert.equal(page.stageH, 480);
    assert.ok(page.canvasW <= 356 && page.canvasH <= 240);
  }
  assert.equal(outOfBounds, 0);

  now += 4000;
  draws = 0;
  page.runTick(26000);
  assert.equal(draws, 1);

  page.onToggleRainLock();
  var prev = [page.watchStyle, page.rotationDeg, page.powerMode];
  page.onCycleStyle();
  page.onRotateScreen();
  page.onCyclePowerMode();
  assert.deepEqual([page.watchStyle, page.rotationDeg, page.powerMode], prev);

  page.onHide();
  page.onDestroy();
  assert.equal(timers.activeIntervals(), 0);
  page.onInit();
  page.runDeferredBoot();
  assert.equal(page.getTickPeriodMs(), 60000);
  assert.equal(timers.activeIntervals(), 1);
  page.onDestroy();

  var c1 = canvasMod.createVectorCanvasRenderer();
  var arcs = 0;
  c1.render({
    fillStyle: '', strokeStyle: '', lineWidth: 1,
    fillRect: function () {}, beginPath: function () {}, moveTo: function () {}, lineTo: function () {},
    closePath: function () {}, stroke: function () {}, fill: function () {},
    arc: function () { arcs += 1; }
  }, {
    phase: 'NAVIGATING', watchStyle: 'MAP_VISUAL', rotationDeg: 90, autoEcoPill: false,
    accentColor: '#00E5FF', hasVectorScene: true,
    layout: { canvasBox: { x: 26, y: 26, w: 308, h: 356 } },
    vectorScene: { route: [{ x: 180, y: 204 }], sideSegs: [], pois: [] }
  }, 1000, true, { w: 242, h: 188 });
  assert.equal(arcs, 1);
});

test('packaged entry-rect & entry-round zips run full boot + 0x02/0x03/0x06 + render inside pure ES5 vm', function () {
  var py = [
    'import base64, json, sys, zipfile',
    'with zipfile.ZipFile(sys.argv[1]) as z:',
    '    print(json.dumps({n: base64.b64encode(z.read(n)).decode("ascii") for n in sorted(z.namelist())}))'
  ].join('\n');

  function loadZipInEs5Vm(files, entryPosix, vmGlobals) {
    var cache = {};
    var ctx = vm.createContext(vmGlobals);
    function req(fromPosix, spec) {
      if (spec.charAt(0) !== '.') throw new Error('external_mod_' + spec);
      var target = path.posix.normalize(path.posix.join(path.posix.dirname(fromPosix), spec));
      if (!files[target] && files[target + '.js']) target += '.js';
      if (!files[target]) throw new Error('missing_zip_mod: ' + target);
      if (cache[target]) return cache[target].exports;
      var mod = { exports: {} };
      cache[target] = mod;
      var src = Buffer.from(files[target], 'base64').toString('utf8');
      var fn = vm.runInContext('(function(require, module, exports){' + src + '\n})', ctx, { filename: target });
      fn(function (s) { return req(target, s); }, mod, mod.exports);
      return mod.exports;
    }
    return req('src/main/js/default/pages/index/__boot__', './' + path.posix.basename(entryPosix));
  }

  var nav02 = hlp.encodeNav02B64(1, 240, 0x81, 0, 'Điện Biên Phủ');
  var vec03 = hlp.encodeVec03B64(2, 18);
  var call06 = hlp.encodeCall06B64(3, 88, 0x01, 'Lan Anh');
  var pyBin = hlp.resolvePythonBin();

  ['watches/huawei-lite-js/dist/entry-rect-408x480-unsigned-bundle.zip',
    'watches/huawei-lite-js/dist/entry-round-466x466-unsigned-bundle.zip'].forEach(function (rel) {
    var files = JSON.parse(cp.execFileSync(pyBin, ['-c', py, path.join(REPO_ROOT, rel)], { encoding: 'utf8' }));
    var bp = JSON.parse(Buffer.from(files['build-profile.json5'], 'base64').toString('utf8'));
    assert.equal(bp.apiType, 'faMode');
    var icon = Buffer.from(files['src/main/resources/base/media/icon.png'], 'base64');
    assert.ok(icon.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])));
    var hml = Buffer.from(files['src/main/js/default/pages/index/index.hml'], 'base64').toString('utf8');
    assert.ok(hml.indexOf('tid="id"') >= 0);
    var cfg = JSON.parse(Buffer.from(files['src/main/config.json'], 'base64').toString('utf8'));
    assert.ok(cfg.module.abilities[0].skills[0].actions.indexOf('action.system.home') >= 0);

    var vmTimers = hlp.makeVirtualTimers(function () { return 50000; });
    var vmReceiver = null;
    var vmSent = [];
    var vmDraws = 0;
    function VmP2p() {}
    VmP2p.prototype.setPeerPkgName = function () {};
    VmP2p.prototype.setPeerFingerPrint = function () {};
    VmP2p.prototype.registerReceiver = function (cb) { vmReceiver = cb; cb.onSuccess(); };
    VmP2p.prototype.unregisterReceiver = function () { vmReceiver = null; };
    VmP2p.prototype.send = function (m, cb) { vmSent.push(m); cb.onSendResult(207); };
    function VmMsg() {}
    function VmBld() {}
    VmBld.prototype.setDescription = function (d) { this.description = d; };
    var vmCanvasCtx = {
      fillStyle: '', strokeStyle: '', lineWidth: 1,
      fillRect: function () { vmDraws += 1; }, beginPath: function () {}, moveTo: function () {},
      lineTo: function () {}, closePath: function () {}, arc: function () {}, stroke: function () {}, fill: function () {}
    };

    var pageObj = loadZipInEs5Vm(files, 'src/main/js/default/pages/index/index.js', {
      setTimeout: vmTimers.setTimeout, clearTimeout: vmTimers.clearTimeout,
      setInterval: vmTimers.setInterval, clearInterval: vmTimers.clearInterval,
      P2pClient: VmP2p, Message: VmMsg, Builder: VmBld
    });
    pageObj.$refs = { navCanvas: { getContext: function () { return vmCanvasCtx; } } };
    pageObj.onInit();
    assert.equal(pageObj.phase, 'IDLE');
    assert.equal(pageObj.bootSplashVisible, true);
    pageObj.onReady();
    assert.equal(vmTimers.fireByDelay(200), 1);
    assert.equal(vmSent.length, 1);
    assert.equal(pageObj.bootSplashVisible, false);

    vmReceiver.onReceiveMessage({ data: nav02 });
    vmReceiver.onReceiveMessage({ data: vec03 });
    vmReceiver.onReceiveMessage({ data: call06 });
    assert.equal(pageObj.phase, 'NAVIGATING');
    assert.equal(pageObj.streetText, 'Điện Biên Phủ');
    assert.equal(pageObj.callVisible, true);
    assert.equal(pageObj.showCanvas, true);
    assert.ok(vmDraws >= 1, 'canvas render() must draw inside pure ES5 vm sandbox');

    pageObj.onDestroy();
    assert.equal(vmTimers.activeTimeouts(), 0);
    assert.equal(vmTimers.activeIntervals(), 0);
  });
});
