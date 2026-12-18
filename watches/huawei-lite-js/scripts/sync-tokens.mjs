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

function copyFilteredAssets() {
  execFileSync(process.execPath, [BUILD_SCRIPT, '--out-dir', TMP_OUT], {
    cwd: REPO_ROOT,
    stdio: 'pipe',
  });
  fs.mkdirSync(path.join(TOKENS_DIR, 'icons-svg'), { recursive: true });
  for (const name of ALLOWED_FILES) {
    fs.copyFileSync(path.join(TMP_OUT, name), path.join(TOKENS_DIR, name));
  }
  const srcSvgDir = path.join(TMP_OUT, 'icons-svg');
  const dstSvgDir = path.join(TOKENS_DIR, 'icons-svg');
  let svgCount = 0;
  for (const entry of fs.readdirSync(srcSvgDir).sort()) {
    if (!entry.endsWith('.svg')) continue;
    fs.copyFileSync(path.join(srcSvgDir, entry), path.join(dstSvgDir, entry));
    svgCount += 1;
  }
  for (const entry of fs.readdirSync(TOKENS_DIR)) {
    if (entry.endsWith('.ets') || entry.endsWith('.mc')) {
      throw new Error(`Forbidden M14 asset leaked into M13 tokens dir: ${entry}`);
    }
  }
  return { copiedFiles: ALLOWED_FILES.length, svgCount };
}

const stats = copyFilteredAssets();
console.log(JSON.stringify({ ok: true, target: 'watches/huawei-lite-js/shared/tokens', ...stats }));
