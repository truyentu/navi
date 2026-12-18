'use strict';
// Shared ES5.1 test helpers for Huawei Lite Wearable M13 tests.

var cp = require('node:child_process');
var uwpMod = require('../shared/generated/uwp.js');

var cachedPythonBin = null;

function resolvePythonBin() {
  if (cachedPythonBin) return cachedPythonBin;
  var candidates = [];
  if (process.env.PYTHON) candidates.push(process.env.PYTHON);
  candidates.push('python3', 'python');
  for (var i = 0; i < candidates.length; i += 1) {
    var r = cp.spawnSync(candidates[i], ['-c', 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)'], { stdio: 'ignore' });
    if (r && r.status === 0) {
      cachedPythonBin = candidates[i];
      return cachedPythonBin;
    }
  }
  throw new Error('Missing Python 3 interpreter (tried PYTHON, python3, python)');
}

function makeVirtualTimers(getNowFn) {
  var getNow = typeof getNowFn === 'function' ? getNowFn : function () { return 0; };
  var nextId = 1;
  var timeouts = [];
  var intervals = [];

  function setTimeoutFn(fn, ms) {
    var id = nextId;
    nextId += 1;
    var delay = typeof ms === 'number' && ms >= 0 ? ms : 0;
    timeouts.push({ id: id, fn: fn, ms: delay, dueAt: getNow() + delay, cleared: false });
    return id;
  }

  function clearTimeoutFn(id) {
    for (var i = 0; i < timeouts.length; i += 1) {
      if (timeouts[i].id === id) timeouts[i].cleared = true;
    }
  }

  function setIntervalFn(fn, ms) {
    var id = nextId;
    nextId += 1;
    intervals.push({ id: id, fn: fn, ms: ms, cleared: false });
    return id;
  }

  function clearIntervalFn(id) {
    for (var i = 0; i < intervals.length; i += 1) {
      if (intervals[i].id === id) intervals[i].cleared = true;
    }
  }

  function fireByDelay(ms) {
    var fired = 0;
    var snap = timeouts.length;
    for (var i = 0; i < snap; i += 1) {
      if (!timeouts[i].cleared && timeouts[i].ms === ms) {
        timeouts[i].cleared = true;
        fired += 1;
        timeouts[i].fn();
      }
    }
    return fired;
  }

  function flushDue(nowMs) {
    var fired = 0;
    var safety = 0;
    while (safety < 2000) {
      safety += 1;
      var best = -1;
      for (var i = 0; i < timeouts.length; i += 1) {
        if (!timeouts[i].cleared && timeouts[i].dueAt <= nowMs) {
          if (best < 0 || timeouts[i].dueAt < timeouts[best].dueAt) best = i;
        }
      }
      if (best < 0) break;
      timeouts[best].cleared = true;
      fired += 1;
      timeouts[best].fn();
    }
    return fired;
  }

  function activeTimeouts() {
    var n = 0;
    for (var i = 0; i < timeouts.length; i += 1) {
      if (!timeouts[i].cleared) n += 1;
    }
    return n;
  }

  function activeIntervals() {
    var n = 0;
    for (var i = 0; i < intervals.length; i += 1) {
      if (!intervals[i].cleared) n += 1;
    }
    return n;
  }

  return {
    timeouts: timeouts,
    intervals: intervals,
    setTimeout: setTimeoutFn,
    clearTimeout: clearTimeoutFn,
    setInterval: setIntervalFn,
    clearInterval: clearIntervalFn,
    fireByDelay: fireByDelay,
    flushDue: flushDue,
    activeTimeouts: activeTimeouts,
    activeIntervals: activeIntervals
  };
}

function encodeNav02B64(seq, distM, flags, hapticCode, street, tripId) {
  var s = Buffer.from(street || 'Trần Hưng Đạo', 'utf8');
  var tid = typeof tripId === 'number' ? tripId & 0xFFFF : 11;
  var b = [
    0xA1, 0x02, seq & 0xFF, (typeof flags === 'number' ? flags : 0x81) & 0xFF,
    tid & 0xFF, (tid >>> 8) & 0xFF, 232, 3, 144, 1, 50, 0, 0, 0, 3, 0,
    distM & 0xFF, (distM >>> 8) & 0xFF, (distM >>> 16) & 0xFF, (distM >>> 24) & 0xFF,
    12, 0, 45, 0, 90, 0, (hapticCode || 0) & 0xFF, 1, 0, s.length
  ];
  for (var i = 0; i < s.length; i += 1) b.push(s[i]);
  b.push(uwpMod.crc8Ccitt(b, b.length));
  return uwpMod.encodeBase64Wrap(b, 1024);
}

function encodeVec03B64(seq, ptCount) {
  var b = [0xA1, 0x03, seq & 0xFF, 0x01, 150, 0, 0, 0, 0, 0, ptCount, 1, 1];
  for (var i = 0; i < ptCount; i += 1) {
    b.push((-90 + i * 4) & 0xFF, (90 - i * 4) & 0xFF);
  }
  b.push((-20) & 0xFF, 0, 20, 0);
  b.push(10, (-10) & 0xFF, 2);
  b.push(uwpMod.crc8Ccitt(b, b.length));
  return uwpMod.encodeBase64Wrap(b, 1024);
}

function encodeCall06B64(seq, callId, flags, caller) {
  var c = Buffer.from(caller || 'Minh Anh', 'utf8');
  var b = [0xA1, 0x06, seq & 0xFF, flags & 0xFF, callId & 0xFF, (callId >>> 8) & 0xFF, 1, c.length];
  for (var i = 0; i < c.length; i += 1) b.push(c[i]);
  b.push(uwpMod.crc8Ccitt(b, b.length));
  return uwpMod.encodeBase64Wrap(b, 1024);
}

function makeNoopCanvasCtx(onDrawFn) {
  return {
    fillStyle: '', strokeStyle: '', lineWidth: 1,
    fillRect: function () { if (onDrawFn) onDrawFn(); },
    beginPath: function () {}, moveTo: function () {}, lineTo: function () {},
    closePath: function () {}, arc: function () {}, stroke: function () {}, fill: function () {}
  };
}

module.exports = {
  resolvePythonBin: resolvePythonBin,
  makeVirtualTimers: makeVirtualTimers,
  makeNoopCanvasCtx: makeNoopCanvasCtx,
  encodeNav02B64: encodeNav02B64,
  encodeVec03B64: encodeVec03B64,
  encodeCall06B64: encodeCall06B64
};
