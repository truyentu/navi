#!/usr/bin/env node
// Dual-target emitter for M15 Zero-SDK Shared Core:
// Compiles strict TS (src/**/*.ts) with `tsc --target ES5 --noEmitHelpers` into
// watches/huawei-lite-js/shared/generated/ and verifies EVERY `.js` file there with
// `acorn --ecma5`, < 48 KB byte cap, <= 300 line cap, 0 TS helpers, 0 ES6 stdlib, and 0 SDK imports.
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const CORE_ROOT = path.resolve(HERE, '..');
const SRC_DIR = path.join(CORE_ROOT, 'src');
const TSCONFIG = path.join(CORE_ROOT, 'tsconfig.es5.json');
const LITE_GEN_DIR = path.resolve(CORE_ROOT, '..', 'huawei-lite-js', 'shared', 'generated');

const MAX_BYTES = 49152; // 48 KB JerryScript cap
const MAX_LINES = 300;
const FORBIDDEN_SDK_RE = new RegExp('@(?:sys' + 'tem|oh' + 'os|k' + 'it)\\.|wear' + 'engine', 'i');
const TS_HELPER_RE = /\b__(?:assign|spreadArray|spreadArrays|spread|rest|extends|awaiter|generator|values|read|createBinding|exportStar|importStar|importDefault)\b/;
const ES6_STDLIB_RE = /\b(?:Object\.assign|Array\.from|Number\.isNaN|Number\.isFinite|new\s+Map|new\s+Set|Symbol\s*\(|Promise\b)|\.(?:includes|find|findIndex|padStart|padEnd|startsWith|endsWith)\s*\(/;

function walkFiles(dir, ext, baseDir) {
  const results = [];
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) results.push(...walkFiles(full, ext, baseDir));
    else if (ent.name.endsWith(ext)) results.push(path.relative(baseDir, full).replace(/\\/g, '/'));
  }
  return results.sort();
}

function assertZeroSdkSources() {
  const tsFiles = walkFiles(SRC_DIR, '.ts', SRC_DIR);
  if (tsFiles.length === 0) throw new Error('No TypeScript source files found in src/');
  for (const rel of tsFiles) {
    const text = fs.readFileSync(path.join(SRC_DIR, rel), 'utf8');
    if (FORBIDDEN_SDK_RE.test(text)) throw new Error(`Zero-SDK violation in src/${rel}`);
    const lines = text.split(/\r?\n/).length;
    if (lines > MAX_LINES) throw new Error(`Source line cap exceeded in src/${rel}: ${lines} > ${MAX_LINES}`);
  }
  return tsFiles;
}

function runTscEs5() {
  const tscBin = path.join(CORE_ROOT, 'node_modules', 'typescript', 'bin', 'tsc');
  if (!fs.existsSync(tscBin)) throw new Error('Missing local typescript compiler (run npm install)');
  const cfg = JSON.parse(fs.readFileSync(TSCONFIG, 'utf8')).compilerOptions || {};
  const libs = Array.isArray(cfg.lib) ? cfg.lib.map((s) => String(s).toUpperCase()) : [];
  if (String(cfg.target || '').toUpperCase() !== 'ES5' || cfg.noEmitHelpers !== true ||
      cfg.importHelpers !== false || libs.length !== 1 || libs[0] !== 'ES5') {
    throw new Error('tsconfig.es5.json must enforce target=ES5, lib=["ES5"], noEmitHelpers=true, importHelpers=false');
  }
  fs.mkdirSync(LITE_GEN_DIR, { recursive: true });
  const res = spawnSync(process.execPath, [tscBin, '-p', TSCONFIG], {
    cwd: CORE_ROOT,
    encoding: 'utf8',
    stdio: 'pipe',
  });
  if (res.status !== 0) {
    process.stderr.write((res.stdout || '') + '\n' + (res.stderr || '') + '\n');
    throw new Error(`tsc ES5 compilation failed (exit ${res.status})`);
  }
}

function verifyAcornEs5AndCaps(expectedRels) {
  const acornBin = path.join(CORE_ROOT, 'node_modules', 'acorn', 'bin', 'acorn');
  if (!fs.existsSync(acornBin)) throw new Error('Missing local acorn parser (run npm install)');
  const emitted = walkFiles(LITE_GEN_DIR, '.js', LITE_GEN_DIR);
  for (const exp of expectedRels) {
    if (!emitted.includes(exp)) throw new Error(`Missing expected emitted file: ${exp}`);
  }
  const results = [];
  for (const rel of emitted) {
    const full = path.join(LITE_GEN_DIR, rel);
    const text = fs.readFileSync(full, 'utf8');
    const bytes = fs.statSync(full).size;
    const lines = text.split(/\r?\n/).length;
    if (bytes >= MAX_BYTES) throw new Error(`Byte cap exceeded in ${rel}: ${bytes} >= ${MAX_BYTES}`);
    if (lines > MAX_LINES) throw new Error(`Line cap exceeded in ${rel}: ${lines} > ${MAX_LINES}`);
    if (FORBIDDEN_SDK_RE.test(text)) throw new Error(`Forbidden SDK reference in ${rel}`);
    if (TS_HELPER_RE.test(text)) throw new Error(`Emitted ES5 file contains forbidden TS helper: ${rel}`);
    if (ES6_STDLIB_RE.test(text)) throw new Error(`Emitted ES5 file uses ES6 runtime stdlib API: ${rel}`);

    const check = spawnSync(process.execPath, [acornBin, '--ecma5', '--silent', full], {
      cwd: CORE_ROOT,
      encoding: 'utf8',
      stdio: 'pipe',
    });
    if (check.status !== 0) {
      process.stderr.write((check.stdout || '') + '\n' + (check.stderr || '') + '\n');
      throw new Error(`acorn --ecma5 failed for ${rel}`);
    }
    results.push({ file: rel, bytes, lines, ecma5: 'PASS' });
  }
  return results;
}

function main() {
  const tsFiles = assertZeroSdkSources();
  runTscEs5();
  const expectedJs = tsFiles.map((f) => f.replace(/\.ts$/, '.js'));
  const verified = verifyAcornEs5AndCaps(expectedJs);
  console.log(JSON.stringify({
    ok: true,
    outDir: 'watches/huawei-lite-js/shared/generated',
    verifiedCount: verified.length,
    files: verified,
  }, null, 2));
}

main();
