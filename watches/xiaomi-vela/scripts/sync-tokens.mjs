#!/usr/bin/env node
// Filtered sync of frozen design-tokens into Xiaomi Vela (M12):
// Emits to debug_output/design-tokens and copies ONLY tokens_es5.js, icons-svg/, asset_manifest.json.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const VELA_ROOT = path.resolve(HERE, '..');
const REPO_ROOT = path.resolve(VELA_ROOT, '..', '..');
const BUILD_SCRIPT = path.join(REPO_ROOT, 'contracts', 'design-tokens', 'build-assets.mjs');
const TMP_OUT = path.join(REPO_ROOT, 'debug_output', 'design-tokens');
const GEN_DIR = path.join(VELA_ROOT, 'shared', 'generated');
const ALLOWED_FILES = ['tokens_es5.js', 'asset_manifest.json'];

function copyFilteredAssets() {
  execFileSync(process.execPath, [BUILD_SCRIPT, '--out-dir', TMP_OUT], {
    cwd: REPO_ROOT,
    stdio: 'pipe',
  });
  fs.mkdirSync(path.join(GEN_DIR, 'icons-svg'), { recursive: true });
  for (const name of ALLOWED_FILES) {
    fs.copyFileSync(path.join(TMP_OUT, name), path.join(GEN_DIR, name));
  }
  const srcSvgDir = path.join(TMP_OUT, 'icons-svg');
  const dstSvgDir = path.join(GEN_DIR, 'icons-svg');
  let svgCount = 0;
  for (const entry of fs.readdirSync(srcSvgDir).sort()) {
    if (!entry.endsWith('.svg')) continue;
    fs.copyFileSync(path.join(srcSvgDir, entry), path.join(dstSvgDir, entry));
    svgCount += 1;
  }
  for (const forbidden of fs.readdirSync(GEN_DIR)) {
    if (forbidden.endsWith('.ets') || forbidden.endsWith('.mc')) {
      throw new Error(`Forbidden M14 asset leaked into M12 generated dir: ${forbidden}`);
    }
  }
  return { copiedFiles: ALLOWED_FILES.length, svgCount };
}

const stats = copyFilteredAssets();
console.log(JSON.stringify({ ok: true, target: 'watches/xiaomi-vela/shared/generated', ...stats }));
