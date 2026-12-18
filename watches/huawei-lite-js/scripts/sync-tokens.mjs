#!/usr/bin/env node
// Filtered sync of frozen design-tokens into Huawei Lite Wearable (M13):
// Emits to debug_output/design-tokens and copies ONLY tokens_es5.js, icons-svg/, asset_manifest.json
// into watches/huawei-lite-js/shared/tokens/ (keeping shared/generated/ dedicated to M15 emit-dual.mjs
// and excluding M14 .ets/.mc artifacts).
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const LITE_ROOT = path.resolve(HERE, '..');
const REPO_ROOT = path.resolve(LITE_ROOT, '..', '..');
const BUILD_SCRIPT = path.join(REPO_ROOT, 'contracts', 'design-tokens', 'build-assets.mjs');
const TMP_OUT = path.join(REPO_ROOT, 'debug_output', 'design-tokens');
const TOKENS_DIR = path.join(LITE_ROOT, 'shared', 'tokens');
const ALLOWED_FILES = ['tokens_es5.js', 'asset_manifest.json'];

function assertNoForbiddenAssets(dir, rootDir) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) {
      assertNoForbiddenAssets(full, rootDir);
    } else if (ent.name.toLowerCase().endsWith('.ets') || ent.name.toLowerCase().endsWith('.mc')) {
      const rel = path.relative(rootDir, full).replace(/\\/g, '/');
      throw new Error(`Forbidden M14 asset leaked into M13 tokens dir: ${rel}`);
    }
  }
}

function copyFilteredAssets() {
  execFileSync(process.execPath, [BUILD_SCRIPT, '--out-dir', TMP_OUT], {
    cwd: REPO_ROOT,
    stdio: 'pipe',
  });
  const dstSvgDir = path.join(TOKENS_DIR, 'icons-svg');
  fs.mkdirSync(dstSvgDir, { recursive: true });
  for (const name of ALLOWED_FILES) {
    fs.copyFileSync(path.join(TMP_OUT, name), path.join(TOKENS_DIR, name));
  }
  const srcSvgDir = path.join(TMP_OUT, 'icons-svg');
  const expectedSvgs = new Set();
  for (const entry of fs.readdirSync(srcSvgDir).sort()) {
    if (!entry.endsWith('.svg')) continue;
    expectedSvgs.add(entry);
    fs.copyFileSync(path.join(srcSvgDir, entry), path.join(dstSvgDir, entry));
  }
  let removedStaleSvgs = 0;
  for (const existing of fs.readdirSync(dstSvgDir).sort()) {
    if (existing.endsWith('.svg') && !expectedSvgs.has(existing)) {
      fs.unlinkSync(path.join(dstSvgDir, existing));
      removedStaleSvgs += 1;
    }
  }
  assertNoForbiddenAssets(TOKENS_DIR, TOKENS_DIR);
  return { copiedFiles: ALLOWED_FILES.length, svgCount: expectedSvgs.size, removedStaleSvgs };
}

const stats = copyFilteredAssets();
console.log(JSON.stringify({ ok: true, target: 'watches/huawei-lite-js/shared/tokens', ...stats }));
