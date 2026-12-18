#!/usr/bin/env node
// Deterministic Xiaomi Vela single-codebase builder for capsule.rpk (192) & band-pro.rpk (336).
// Stages target manifest + shared/src inside gitignored debug_output/vela-stage/,
// sanitizes env keys (incl. JS reserved words) for conditional-compilation-webpack-plugin,
// runs `aiot build --enable-jsc`, guards against silent exit-0 errors, and copies `.rpk`.
import { spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const HERE = path.dirname(fileURLToPath(import.meta.url));
const VELA_ROOT = path.resolve(HERE, '..');
const REPO_ROOT = path.resolve(VELA_ROOT, '..', '..');
const { resolveTarget } = require(path.join(VELA_ROOT, 'quickapp.config.js'));
const condLoader = require(path.join(VELA_ROOT, 'node_modules', 'conditional-compilation-webpack-plugin', 'loader.js'));

const VALID_JS_ID_RE = /^[A-Za-z_$][A-Za-z0-9_$]*$/;
const RESERVED_JS_WORDS = new Set([
  'break', 'case', 'catch', 'class', 'const', 'continue', 'debugger', 'default', 'delete',
  'do', 'else', 'enum', 'export', 'extends', 'false', 'finally', 'for', 'function', 'if',
  'import', 'in', 'instanceof', 'let', 'new', 'null', 'return', 'super', 'switch', 'this',
  'throw', 'true', 'try', 'typeof', 'var', 'void', 'while', 'with', 'yield', 'await',
  'implements', 'interface', 'package', 'private', 'protected', 'public', 'static',
]);

function isSafeEnvKey(k) {
  return VALID_JS_ID_RE.test(k) && !RESERVED_JS_WORDS.has(k);
}

function buildCleanEnv(targetName, enableJsc) {
  const clean = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (isSafeEnvKey(k) && typeof v === 'string') clean[k] = v;
  }
  clean.TARGET = targetName;
  clean.VELA_ENABLE_JSC = enableJsc ? '1' : '0';
  return clean;
}

function preprocessUxWithConditionalLoader(filePath, targetName) {
  const raw = fs.readFileSync(filePath, 'utf8');
  const savedEnv = { ...process.env };
  for (const k of Object.keys(process.env)) {
    if (!isSafeEnvKey(k)) delete process.env[k];
  }
  process.env.TARGET = targetName;
  let result = raw;
  try {
    condLoader.call(
      {
        resourcePath: filePath,
        async: () => (err, out) => {
          if (err) throw err;
          result = out;
        },
      },
      raw,
    );
  } finally {
    for (const k of Object.keys(process.env)) {
      if (!(k in savedEnv)) delete process.env[k];
    }
    Object.assign(process.env, savedEnv);
  }
  fs.writeFileSync(filePath, result, 'utf8');
}

function copyDir(src, dst, targetName) {
  fs.mkdirSync(dst, { recursive: true });
  for (const ent of fs.readdirSync(src, { withFileTypes: true })) {
    const s = path.join(src, ent.name);
    const d = path.join(dst, ent.name);
    if (ent.isDirectory()) {
      copyDir(s, d, targetName);
    } else {
      fs.copyFileSync(s, d);
      if (targetName && ent.name.endsWith('.ux')) {
        preprocessUxWithConditionalLoader(d, targetName);
      }
    }
  }
}

function ensureNodeModulesLink(stageDir) {
  const realNm = path.join(VELA_ROOT, 'node_modules');
  const stageNm = path.join(stageDir, 'node_modules');
  if (!fs.existsSync(realNm)) {
    throw new Error('Missing watches/xiaomi-vela/node_modules (run npm install first)');
  }
  if (!fs.existsSync(stageNm)) {
    fs.symlinkSync(realNm, stageNm, process.platform === 'win32' ? 'junction' : 'dir');
  }
}

function findFreshRpk(distDir, minMtimeMs) {
  if (!fs.existsSync(distDir)) return null;
  const rpks = fs.readdirSync(distDir).filter((f) => f.endsWith('.rpk')).sort();
  for (const name of rpks) {
    const full = path.join(distDir, name);
    if (fs.statSync(full).mtimeMs >= minMtimeMs - 1000) return full;
  }
  return null;
}

function sha256File(filePath) {
  return crypto.createHash('sha256').update(fs.readFileSync(filePath)).digest('hex');
}

function main(argv) {
  const enableJsc = !argv.includes('--no-jsc');
  const targetCfg = resolveTarget(process.env.TARGET);
  const stageDir = path.join(REPO_ROOT, 'debug_output', 'vela-stage', targetCfg.target.toLowerCase());
  const outDistDir = path.join(VELA_ROOT, 'dist');

  fs.mkdirSync(stageDir, { recursive: true });
  copyDir(path.join(VELA_ROOT, 'src'), path.join(stageDir, 'src'), targetCfg.target);
  copyDir(path.join(VELA_ROOT, 'shared'), path.join(stageDir, 'shared'), null);
  fs.copyFileSync(path.join(VELA_ROOT, 'quickapp.config.js'), path.join(stageDir, 'quickapp.config.js'));
  fs.copyFileSync(path.join(VELA_ROOT, 'package.json'), path.join(stageDir, 'package.json'));
  fs.copyFileSync(path.join(VELA_ROOT, targetCfg.manifestPath), path.join(stageDir, 'src', 'manifest.json'));
  ensureNodeModulesLink(stageDir);

  const aiotBin = path.join(VELA_ROOT, 'node_modules', 'aiot-toolkit', 'lib', 'bin.js');
  const cliArgs = [aiotBin, 'build'];
  if (enableJsc) cliArgs.push('--enable-jsc');

  const buildStartMs = Date.now();
  const res = spawnSync(process.execPath, cliArgs, {
    cwd: stageDir,
    env: buildCleanEnv(targetCfg.target, enableJsc),
    encoding: 'utf8',
    stdio: 'pipe',
  });
  const combinedLogs = (res.stdout || '') + '\n' + (res.stderr || '');
  if (res.status !== 0 || /webpack error|Build Error:|build error/i.test(combinedLogs)) {
    process.stderr.write(combinedLogs + '\n');
    throw new Error(`aiot build failed for ${targetCfg.target} (exit ${res.status})`);
  }

  const builtRpk = findFreshRpk(path.join(stageDir, 'dist'), buildStartMs);
  if (!builtRpk) {
    process.stderr.write(combinedLogs + '\n');
    throw new Error(`No fresh .rpk artifact produced in ${path.join(stageDir, 'dist')}`);
  }
  fs.mkdirSync(outDistDir, { recursive: true });
  const finalRpk = path.join(outDistDir, targetCfg.artifactName);
  fs.copyFileSync(builtRpk, finalRpk);

  console.log(JSON.stringify({
    ok: true,
    target: targetCfg.target,
    designWidth: targetCfg.designWidth,
    enableJsc,
    artifact: path.relative(VELA_ROOT, finalRpk).replace(/\\/g, '/'),
    bytes: fs.statSync(finalRpk).size,
    sha256: sha256File(finalRpk),
  }));
}

main(process.argv.slice(2));
