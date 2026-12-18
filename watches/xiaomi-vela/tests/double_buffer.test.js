'use strict';

var test = require('node:test');
var assert = require('node:assert/strict');

var doubleBuffer = require('../shared/double_buffer.js');

var PNG_SIG = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

function makePngBytes(len) {
  var buf = new Uint8Array(len);
  for (var i = 0; i < PNG_SIG.length; i += 1) buf[i] = PNG_SIG[i];
  for (var j = PNG_SIG.length; j < len; j += 1) buf[j] = (j * 29 + 7) & 0xFF;
  return buf;
}

function makeAsyncFileAdapter() {
  var pendingWrites = [];
  var storage = {};
  return {
    pendingWrites: pendingWrites,
    storage: storage,
    writeArrayBuffer: function (opts) {
      assert.equal(opts.buffer instanceof Uint8Array, true, 'Vela file.writeArrayBuffer must receive Uint8Array');
      pendingWrites.push(opts);
    },
    resolveNext: function () {
      var req = pendingWrites.shift();
      storage[req.uri] = new Uint8Array(req.buffer);
      if (req.success) req.success();
    },
    rejectNext: function (code) {
      var req = pendingWrites.shift();
      if (req.fail) req.fail('io_err', code || 301);
    }
  };
}

test('createDoubleBuffer performs zero disk writes or PNG decode at init (Safe-Boot)', function () {
  var fsMock = makeAsyncFileAdapter();
  var t0 = Date.now();
  var db = doubleBuffer.createDoubleBuffer({ target: 'CAPSULE', fileAdapter: fsMock });
  assert.ok(Date.now() - t0 < 50);
  assert.equal(fsMock.pendingWrites.length, 0);
  assert.equal(db.getActiveUri(), '');
  assert.equal(db.hasValidFrame(), false);
});

test('async writeArrayBuffer does NOT swap activeUri until success() fires, and queues latest writeInFlight', function () {
  var fsMock = makeAsyncFileAdapter();
  var db = doubleBuffer.createDoubleBuffer({ target: 'BANDPRO', fileAdapter: fsMock });
  var callbacks = [];

  var img1 = makePngBytes(900);
  var r1 = db.ingestChunk({
    tripId: 1024, bitmapId: 1, chunkIdx: 0, chunkTotal: 2, width: 200, height: 200, fmt: 2,
    chunkData: img1.slice(0, 680)
  }, 1000, 1024);
  assert.equal(r1.status, 'partial');

  var r2 = db.ingestChunk({
    tripId: 1024, bitmapId: 1, chunkIdx: 1, chunkTotal: 2, width: 200, height: 200, fmt: 2,
    chunkData: img1.slice(680)
  }, 1050, 1024, function (res) { callbacks.push(res); });
  assert.equal(r2.status, 'writing');
  assert.equal(db.isWriteInFlight(), true);
  assert.equal(db.getActiveUri(), ''); // Must NOT flip before async write completes!

  // Second bitmap arriving while writeInFlight is queued latest-only
  var rQueued = db.ingestChunk({
    tripId: 1024, bitmapId: 2, chunkIdx: 0, chunkTotal: 1, width: 172, height: 172, fmt: 1,
    chunkData: makePngBytes(400)
  }, 1100, 1024, function (res) { callbacks.push(res); });
  assert.equal(rQueued.status, 'queued_write');
  assert.equal(fsMock.pendingWrites.length, 1);

  // Resolve bitmap 1 -> flips to m0.png and immediately starts queued bitmap 2 on m1.png
  fsMock.resolveNext();
  assert.equal(db.getActiveUri(), 'internal://files/m0.png');
  assert.equal(callbacks[0].status, 'swapped');
  assert.equal(fsMock.pendingWrites.length, 1);
  assert.equal(fsMock.pendingWrites[0].uri, 'internal://files/m1.png');

  // Resolve bitmap 2 -> flips to m1.png
  fsMock.resolveNext();
  assert.equal(db.getActiveUri(), 'internal://files/m1.png');
  assert.equal(callbacks[1].status, 'swapped');
  assert.equal(db.isWriteInFlight(), false);
});

test('async writeArrayBuffer fail() keeps old activeUri intact and reports write_failed', function () {
  var fsMock = makeAsyncFileAdapter();
  var db = doubleBuffer.createDoubleBuffer({ target: 'CAPSULE', fileAdapter: fsMock });
  var results = [];

  db.ingestChunk({
    tripId: 10, bitmapId: 1, chunkIdx: 0, chunkTotal: 1, width: 176, height: 200, fmt: 2,
    chunkData: makePngBytes(200)
  }, 1000, 10, function (r) { results.push(r); });
  fsMock.resolveNext();
  assert.equal(db.getActiveUri(), 'internal://files/m0.png');

  db.ingestChunk({
    tripId: 10, bitmapId: 2, chunkIdx: 0, chunkTotal: 1, width: 176, height: 200, fmt: 2,
    chunkData: makePngBytes(200)
  }, 2000, 10, function (r) { results.push(r); });
  fsMock.rejectNext(305);

  assert.equal(results[1].status, 'write_failed');
  assert.equal(results[1].reasonCode, 305);
  assert.equal(db.getActiveUri(), 'internal://files/m0.png'); // Still safely showing previous valid slot

  // Sync throw from native writeArrayBuffer does not lock writeInFlight forever
  var throwingDb = doubleBuffer.createDoubleBuffer({
    target: 'CAPSULE',
    fileAdapter: { writeArrayBuffer: function () { throw new Error('native_fault'); } }
  });
  var threw = throwingDb.ingestChunk({
    tripId: 10, bitmapId: 9, chunkIdx: 0, chunkTotal: 1, width: 176, height: 200, fmt: 2,
    chunkData: makePngBytes(120)
  }, 3000, 10);
  assert.equal(threw.status, 'write_failed');
  assert.equal(throwingDb.isWriteInFlight(), false);
});

test('rejects IDLE tripId=0, stale trip_id, fmt=3 RLE_4C, mismatched chunks, >2500B, >220px, bad PNG', function () {
  var fsMock = makeAsyncFileAdapter();
  var db = doubleBuffer.createDoubleBuffer({ target: 'BANDPRO', fileAdapter: fsMock });

  assert.equal(db.ingestChunk({
    tripId: 0, bitmapId: 1, chunkIdx: 0, chunkTotal: 1, width: 200, height: 200, fmt: 2, chunkData: makePngBytes(120)
  }, 1000, 0).status, 'dropped_stale_trip');

  assert.equal(db.ingestChunk({
    tripId: 1024, bitmapId: 1, chunkIdx: 0, chunkTotal: 1, width: 200, height: 200, fmt: 3, chunkData: makePngBytes(120)
  }, 1000, 1024).status, 'rejected_unsupported_fmt');

  assert.equal(db.ingestChunk({
    tripId: 1024, bitmapId: 2, chunkIdx: 0, chunkTotal: 1, width: 240, height: 240, fmt: 2, chunkData: makePngBytes(120)
  }, 1000, 1024).status, 'rejected_viewport');

  // Chunk metadata mismatch on same bitmapId
  db.ingestChunk({
    tripId: 1024, bitmapId: 5, chunkIdx: 0, chunkTotal: 2, width: 200, height: 200, fmt: 2, chunkData: makePngBytes(200)
  }, 1000, 1024);
  assert.equal(db.ingestChunk({
    tripId: 1024, bitmapId: 5, chunkIdx: 1, chunkTotal: 2, width: 172, height: 172, fmt: 2, chunkData: new Uint8Array(100)
  }, 1050, 1024).status, 'rejected_chunk_mismatch');

  assert.equal(db.ingestChunk({
    tripId: 1024, bitmapId: 3, chunkIdx: 0, chunkTotal: 1, width: 200, height: 200, fmt: 2,
    chunkData: Uint8Array.from([1, 2, 3, 4, 5, 6, 7, 8, 9])
  }, 1000, 1024).status, 'rejected_invalid_png');

  for (var i = 0; i < 3; i += 1) {
    db.ingestChunk({
      tripId: 1024, bitmapId: 4, chunkIdx: i, chunkTotal: 4, width: 200, height: 200, fmt: 2,
      chunkData: i === 0 ? makePngBytes(680) : new Uint8Array(680)
    }, 1100 + i, 1024);
  }
  assert.equal(db.ingestChunk({
    tripId: 1024, bitmapId: 4, chunkIdx: 3, chunkTotal: 4, width: 200, height: 200, fmt: 2,
    chunkData: new Uint8Array(680)
  }, 1104, 1024).status, 'rejected_size_cap');
  assert.equal(fsMock.pendingWrites.length, 0);
});

test('Anti-Black-Screen resets cleanly with resetDroughtWindow and ignores eco-frozen straights', function () {
  var db = doubleBuffer.createDoubleBuffer({ target: 'CAPSULE' });
  db.markMapRequested(1000);
  assert.equal(db.checkDrought(5999, true, false), null);
  assert.equal(db.checkDrought(6500, true, true), null);
  var err = db.checkDrought(6001, true, false);
  assert.ok(err && err.reasonCode === 1 && err.droughtMs === 5001);

  // Resetting drought window (e.g. exiting eco freeze or re-entering MAP_VISUAL) starts fresh 5s timer
  db.resetDroughtWindow(10000);
  assert.equal(db.checkDrought(14000, true, false), null);
  var err2 = db.checkDrought(15001, true, false);
  assert.ok(err2 && err2.droughtMs === 5001);
});
