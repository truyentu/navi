'use strict';
// Async atomic double-buffer MicroBitmap manager (m0.png / m1.png) for Xiaomi Vela.
// Zero disk I/O or PNG decode during construction (Vela Safe-Boot < 50 ms).
// Passes Uint8Array to @system.file.writeArrayBuffer and swaps activeUri ONLY inside success().

var PNG_MAGIC = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
var SLOT_URIS = ['internal://files/m0.png', 'internal://files/m1.png'];
var DEFAULT_DROUGHT_MS = 5000;

var TARGET_LIMITS = {
  CAPSULE: { maxW: 176, maxH: 200, maxBytes: 2500 },
  BANDPRO: { maxW: 220, maxH: 220, maxBytes: 2500 }
};

function hasPngSignature(bytes) {
  if (!bytes || bytes.length < PNG_MAGIC.length) return false;
  for (var i = 0; i < PNG_MAGIC.length; i += 1) {
    if (bytes[i] !== PNG_MAGIC[i]) return false;
  }
  return true;
}

function createDoubleBuffer(opts) {
  var cfg = opts || {};
  var targetKey = String(cfg.target || 'CAPSULE').toUpperCase();
  var limits = TARGET_LIMITS[targetKey] || TARGET_LIMITS.CAPSULE;
  var maxBytes = typeof cfg.maxPngBytes === 'number' ? cfg.maxPngBytes : limits.maxBytes;
  var droughtLimitMs = typeof cfg.droughtMs === 'number' ? cfg.droughtMs : DEFAULT_DROUGHT_MS;
  var fileAdapter = cfg.fileAdapter || null;

  var activeSlot = -1;
  var activeUri = '';
  var activeWidth = 0;
  var activeHeight = 0;
  var activeBitmapId = -1;
  var lastFrameAtMs = 0;
  var mapRequestedAtMs = 0;
  var droughtReported = false;
  var pending = null;
  var writeInFlight = false;
  var queuedWrite = null;
  var generation = 0;

  function resetPending() { pending = null; }

  function resetTrip() {
    generation += 1;
    pending = null;
    queuedWrite = null;
    activeSlot = -1;
    activeUri = '';
    activeWidth = 0;
    activeHeight = 0;
    activeBitmapId = -1;
    lastFrameAtMs = 0;
    mapRequestedAtMs = 0;
    droughtReported = false;
  }

  function resetDroughtWindow(nowMs) {
    mapRequestedAtMs = nowMs || 0;
    lastFrameAtMs = 0;
    droughtReported = false;
  }

  function markMapRequested(nowMs) {
    if (mapRequestedAtMs === 0) mapRequestedAtMs = nowMs || 0;
  }

  function flushNextQueued() {
    if (writeInFlight || !queuedWrite) return;
    var next = queuedWrite;
    queuedWrite = null;
    commitToInactiveSlot(next.bytes, next.meta, next.nowMs, next.onResult);
  }

  function commitToInactiveSlot(bytes, meta, nowMs, onResult) {
    if (writeInFlight) {
      queuedWrite = { bytes: bytes, meta: meta, nowMs: nowMs, onResult: onResult };
      return { status: 'queued_write', bitmapId: meta.bitmapId };
    }
    var nextSlot = activeSlot === 0 ? 1 : 0;
    var nextUri = SLOT_URIS[nextSlot];
    var writeGen = generation;

    function finishSuccess() {
      writeInFlight = false;
      if (writeGen !== generation) {
        flushNextQueued();
        return { status: 'dropped_stale_trip', bitmapId: meta.bitmapId };
      }
      activeSlot = nextSlot;
      activeUri = nextUri;
      activeWidth = meta.width;
      activeHeight = meta.height;
      activeBitmapId = meta.bitmapId;
      lastFrameAtMs = nowMs;
      mapRequestedAtMs = nowMs;
      droughtReported = false;
      var result = {
        status: 'swapped', slot: activeSlot, uri: activeUri,
        bitmapId: activeBitmapId, totalBytes: bytes.length, width: activeWidth, height: activeHeight
      };
      if (typeof onResult === 'function') onResult(result);
      flushNextQueued();
      return result;
    }

    function finishFail(errCode) {
      writeInFlight = false;
      var result = { status: 'write_failed', reasonCode: errCode || 2, uri: nextUri, bitmapId: meta.bitmapId };
      if (writeGen === generation && typeof onResult === 'function') onResult(result);
      flushNextQueued();
      return result;
    }

    if (!fileAdapter || typeof fileAdapter.writeArrayBuffer !== 'function') {
      return finishSuccess();
    }

    writeInFlight = true;
    var syncOutcome = { status: 'writing', uri: nextUri, bitmapId: meta.bitmapId };
    var payloadCopy = new Uint8Array(bytes);
    try {
      fileAdapter.writeArrayBuffer({
        uri: nextUri,
        buffer: payloadCopy,
        success: function () { syncOutcome = finishSuccess(); },
        fail: function (_msg, code) { syncOutcome = finishFail(code || 2); }
      });
    } catch (_err) {
      syncOutcome = finishFail(2);
    }
    return syncOutcome;
  }

  function ingestChunk(frame, nowMs, activeTripId, onResult) {
    if (typeof activeTripId !== 'number' || activeTripId <= 0 || frame.tripId !== activeTripId) {
      return { status: 'dropped_stale_trip', bitmapId: frame.bitmapId };
    }
    if (frame.fmt !== 1 && frame.fmt !== 2) {
      resetPending();
      return { status: 'rejected_unsupported_fmt', fmt: frame.fmt };
    }
    if (frame.width > limits.maxW || frame.height > limits.maxH) {
      resetPending();
      return { status: 'rejected_viewport', width: frame.width, height: frame.height };
    }
    if (!pending || pending.bitmapId !== frame.bitmapId || pending.tripId !== frame.tripId) {
      pending = {
        tripId: frame.tripId, bitmapId: frame.bitmapId, chunkTotal: frame.chunkTotal,
        width: frame.width, height: frame.height, fmt: frame.fmt,
        chunks: new Array(frame.chunkTotal), received: 0, totalBytes: 0
      };
    } else if (pending.chunkTotal !== frame.chunkTotal || pending.width !== frame.width ||
        pending.height !== frame.height || pending.fmt !== frame.fmt) {
      resetPending();
      return { status: 'rejected_chunk_mismatch', bitmapId: frame.bitmapId };
    }

    if (!pending.chunks[frame.chunkIdx]) {
      pending.chunks[frame.chunkIdx] = frame.chunkData;
      pending.received += 1;
      pending.totalBytes += frame.chunkData.length;
    }
    if (pending.totalBytes > maxBytes) {
      resetPending();
      return { status: 'rejected_size_cap', maxBytes: maxBytes };
    }
    if (pending.received < pending.chunkTotal) {
      return { status: 'partial', bitmapId: frame.bitmapId, received: pending.received, total: pending.chunkTotal };
    }

    var merged = new Uint8Array(pending.totalBytes);
    var offset = 0;
    for (var i = 0; i < pending.chunkTotal; i += 1) {
      if (!pending.chunks[i]) {
        resetPending();
        return { status: 'rejected_incomplete' };
      }
      merged.set(pending.chunks[i], offset);
      offset += pending.chunks[i].length;
    }

    var meta = { bitmapId: pending.bitmapId, width: pending.width, height: pending.height, fmt: pending.fmt };
    resetPending();
    if (!hasPngSignature(merged)) {
      return { status: 'rejected_invalid_png' };
    }
    return commitToInactiveSlot(merged, meta, nowMs, onResult);
  }

  function checkDrought(nowMs, isMapVisible, isEcoFrozen) {
    if (!isMapVisible || isEcoFrozen || droughtReported) return null;
    var baseline = lastFrameAtMs > 0 ? lastFrameAtMs : mapRequestedAtMs;
    if (baseline === 0) {
      mapRequestedAtMs = nowMs;
      return null;
    }
    var elapsed = nowMs - baseline;
    if (elapsed > droughtLimitMs) {
      droughtReported = true;
      return { droughtMs: elapsed, reasonCode: 1 };
    }
    return null;
  }

  function reportRenderError(nowMs) {
    droughtReported = true;
    var refTs = lastFrameAtMs > 0 ? lastFrameAtMs : mapRequestedAtMs;
    return {
      droughtMs: refTs > 0 ? Math.max(0, nowMs - refTs) : droughtLimitMs + 1,
      reasonCode: 2
    };
  }

  return {
    ingestChunk: ingestChunk,
    markMapRequested: markMapRequested,
    resetDroughtWindow: resetDroughtWindow,
    checkDrought: checkDrought,
    reportRenderError: reportRenderError,
    resetTrip: resetTrip,
    isWriteInFlight: function () { return writeInFlight; },
    getActiveUri: function () { return activeUri; },
    getActiveSlot: function () { return activeSlot; },
    getDimensions: function () { return { width: activeWidth, height: activeHeight }; },
    hasValidFrame: function () { return activeSlot >= 0 && activeUri.length > 0; }
  };
}

module.exports = {
  SLOT_URIS: SLOT_URIS,
  TARGET_LIMITS: TARGET_LIMITS,
  hasPngSignature: hasPngSignature,
  createDoubleBuffer: createDoubleBuffer
};
