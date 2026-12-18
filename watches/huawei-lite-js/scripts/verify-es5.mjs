#!/usr/bin/env node
// Fail-closed ES5.1 & Huawei Lite Wearable M13 safety verifier.
// Checks EVERY .js file under watches/huawei-lite-js/ with `acorn --ecma5`, < 48 KB, <= 300L,
// .hml/.css <= 280L & 0 negative CSS margins, config/build-profile API 6 & 0 forbidden tokens.
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const LITE_ROOT = path.resolve(HERE, '..');
const SKIP_DIRS = new Set(['node_modules', 'dist', 'build', '.hvigor']);

const MAX_JS_BYTES = 49152;
const MAX_JS_LINES = 300;
const MAX_UI_LINES = 280;

const COMMENT_OR_STR_RE = /\/\/[^\n]*|\/\*[\s\S]*?\*\/|'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"/g;
const SEND_FILE_RE = /\bsendFile\s*\(/;
const ON_INIT_RE = /\bonInit\s*(?::\s*function\s*)?\([^)]*\)\s*\{([^}]{0,1200})\}/g;
const PING_RE = /P2pClient\.ping\s*\(/;
const INTERVAL_RE = /\bsetInterval\s*\([^,]+,\s*(\d+)\s*\)/g;
const NEG_MARGIN_RE = /margin(?:-[a-z]+)?\s*:\s*[^;{}]*?(?<=[\s:])-\d*\.?\d/i;
const ES6_STDLIB_RE = /\b(?:Object\.(?:assign|values|entries|fromEntries)|Array\.from|Array\.prototype\.fill|String\.prototype\.repeat|Math\.trunc|Number\.isNaN|Number\.isFinite|new\s+(?:Map|Set|WeakMap|Proxy|TextDecoder)|WeakMap\b|Proxy\b|TextDecoder\b|Symbol\s*\(|Promise\b|globalThis\b)|\.(?:includes|find|findIndex|padStart|padEnd|startsWith|endsWith|repeat)\s*\(|(?<!\bctx)\.fill\s*\(\s*[^)\s]/;
const CROSS_VENDOR_RE = new RegExp(
  'huawei-next-' + 'arkts|@(?:k' + 'it|oh' + 'os)\\.|' +
  'xiao' + 'mi-|amaz' + 'fit-|gar' + 'min-|wear' + 'os-',
  'i'
);

function findAcornBin() {
  const candidates = [
    path.join(LITE_ROOT, 'node_modules', 'acorn', 'bin', 'acorn'),
    path.resolve(LITE_ROOT, '..', 'huawei-shared-core', 'node_modules', 'acorn', 'bin', 'acorn'),
  ];
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  throw new Error('Missing acorn CLI binary (expected in node_modules or huawei-shared-core)');
}

function stripJsCommentsAndStrings(src) {
  return src.replace(COMMENT_OR_STR_RE, (tok) => (tok[0] === '\'' || tok[0] === '"' ? '\'\'' : ' '));
}

function walkFiles(dir, baseDir) {
  const out = [];
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (SKIP_DIRS.has(ent.name)) continue;
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) out.push(...walkFiles(full, baseDir));
    else out.push({ rel: path.relative(baseDir, full).replace(/\\/g, '/'), full });
  }
  return out.sort((a, b) => a.rel.localeCompare(b.rel));
}

function checkJsContent(rel, text, acornBin, fullPath) {
  const errs = [];
  const code = stripJsCommentsAndStrings(text);
  if (SEND_FILE_RE.test(code)) errs.push(`${rel}: forbidden sendFile()`);
  ON_INIT_RE.lastIndex = 0;
  let m;
  while ((m = ON_INIT_RE.exec(code)) !== null) {
    if (PING_RE.test(m[1])) errs.push(`${rel}: synchronous P2pClient.ping() inside onInit`);
  }
  INTERVAL_RE.lastIndex = 0;
  while ((m = INTERVAL_RE.exec(code)) !== null) {
    if (Number(m[1]) < 200) errs.push(`${rel}: setInterval < 200ms (${m[1]}ms)`);
  }
  if (!rel.startsWith('tests/') && ES6_STDLIB_RE.test(code)) {
    errs.push(`${rel}: ES6 runtime stdlib API forbidden on JerryScript ES5.1`);
  }
  if (CROSS_VENDOR_RE.test(text)) errs.push(`${rel}: cross-vendor or ArkTS token detected`);

  const args = fullPath ? [acornBin, '--ecma5', '--silent', fullPath] : [acornBin, '--ecma5', '--silent'];
  const res = spawnSync(process.execPath, args, {
    input: fullPath ? undefined : text,
    encoding: 'utf8',
    stdio: 'pipe',
  });
  if (res.status !== 0) errs.push(`${rel}: acorn --ecma5 syntax error: ${(res.stderr || '').trim()}`);
  return errs;
}

function checkConfigContent(rel, text, fullPath) {
  const errs = [];
  const name = path.basename(rel).toLowerCase();
  if (text.includes('480' + '*408')) errs.push(`${rel}: forbidden swapped screenWindow`);
  if (text.includes('compile' + 'SdkVersion') || text.includes('6010' + '1024')) {
    errs.push(`${rel}: forbidden DevEco 6.x apiVersion token`);
  }
  if (name === 'config.json') {
    let data;
    try { data = JSON.parse(text); } catch { return [...errs, `${rel}: invalid JSON`]; }
    const api = data?.app?.apiVersion || data?.apiVersion || {};
    if (api.compatible !== 6) errs.push(`${rel}: apiVersion.compatible must be 6 (got ${api.compatible})`);
    if (typeof api.target === 'number' && api.target > 6) errs.push(`${rel}: apiVersion.target=${api.target} > 6`);
    const dt = data?.module?.deviceType;
    if (!Array.isArray(dt) || !dt.includes('liteWearable')) errs.push(`${rel}: deviceType must include liteWearable`);
    const sw = data?.module?.distroFilter?.screenWindow?.value;
    if (!Array.isArray(sw) || sw.length === 0) errs.push(`${rel}: missing distroFilter.screenWindow.value`);
    const ab0 = data?.module?.abilities?.[0];
    const actions = ab0?.skills?.[0]?.actions || [];
    if (!actions.includes('action.system.home')) errs.push(`${rel}: abilities[0] missing launcher home skill`);
    if (fullPath && ab0?.icon === '$media:icon') {
      const iconPath = path.join(path.dirname(fullPath), 'resources', 'base', 'media', 'icon.png');
      if (!fs.existsSync(iconPath)) errs.push(`${rel}: missing $media:icon resource ${iconPath}`);
      else {
        const hdr = fs.readFileSync(iconPath).subarray(0, 8);
        if (!hdr.equals(Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))) {
          errs.push(`${rel}: invalid PNG signature in $media:icon`);
        }
      }
    }
  } else if (name === 'build-profile.json5') {
    let bp;
    try { bp = JSON.parse(text); } catch { return [...errs, `${rel}: invalid JSON5/JSON`]; }
    const normRel = rel.replace(/\\/g, '/');
    if (normRel.startsWith('targets/')) {
      if (bp?.apiType !== 'faMode') errs.push(`${rel}: module build-profile must set apiType="faMode"`);
      if (bp?.apiVersion) {
        if (bp.apiVersion.compatible !== 6) errs.push(`${rel}: apiVersion.compatible must be 6`);
        if (typeof bp.apiVersion.target === 'number' && bp.apiVersion.target > 6) {
          errs.push(`${rel}: apiVersion.target > 6`);
        }
      }
    } else if (Array.isArray(bp?.app?.products) && bp.app.products.length > 0) {
      for (const prod of bp.app.products) {
        if (prod?.apiVersion?.compatible !== 6) {
          errs.push(`${rel}: product ${prod?.name || '?'} apiVersion.compatible must be 6`);
        }
        if (typeof prod?.apiVersion?.target === 'number' && prod.apiVersion.target > 6) {
          errs.push(`${rel}: product ${prod?.name || '?'} apiVersion.target > 6`);
        }
      }
    } else if (bp?.apiVersion) {
      if (bp.apiVersion.compatible !== 6) errs.push(`${rel}: apiVersion.compatible must be 6`);
      if (typeof bp.apiVersion.target === 'number' && bp.apiVersion.target > 6) errs.push(`${rel}: apiVersion.target > 6`);
    } else {
      errs.push(`${rel}: root build-profile missing app.products[*].apiVersion.compatible=6`);
    }
  }
  return errs;
}

function checkUiContent(rel, text) {
  const errs = [];
  const lines = text.split(/\r?\n/).length;
  if (lines > MAX_UI_LINES) errs.push(`${rel}: ${lines} lines > ${MAX_UI_LINES}`);
  if (NEG_MARGIN_RE.test(text)) errs.push(`${rel}: negative CSS margin unsupported on Huawei Lite`);
  return errs;
}

function runSelfTestNegatives(acornBin) {
  const cases = [
    { name: 'es6_const_arrow', errs: checkJsContent('shared/bad.js', 'const f = () => 1;\n', acornBin, null) },
    { name: 'send_file', errs: checkJsContent('shared/bad.js', 'P2pClient.sendFile("a");\n', acornBin, null) },
    { name: 'ping_in_oninit', errs: checkJsContent('shared/bad.js', 'var x = { onInit: function () { P2pClient.ping(); } };\n', acornBin, null) },
    { name: 'interval_100ms', errs: checkJsContent('shared/bad.js', 'setInterval(tick, 100);\n', acornBin, null) },
    { name: 'swapped_window', errs: checkConfigContent('targets/entry-rect/src/main/config.json', '{"screenWindow":["' + '480*408' + '"]}', null) },
    { name: 'api_ver_7', errs: checkConfigContent('targets/entry-rect/src/main/config.json', '{"app":{"apiVersion":{"compatible":7,"target":7}}}', null) },
    { name: 'deveco6_token', errs: checkConfigContent('build-profile.json5', '{"' + 'compile' + 'SdkVersion":"6.0.0"}', null) },
    { name: 'neg_margin_css', errs: checkUiContent('targets/entry-rect/index.css', '.a { margin-top: -6px; }\n') },
    { name: 'cross_vendor', errs: checkJsContent('shared/bad.js', '// @' + 'kit.wear' + 'engine\nvar a = 1;\n', acornBin, null) },
    { name: 'cross_vendor_ohos', errs: checkJsContent('shared/bad.js', '// @' + 'ohos.router\nvar a = 1;\n', acornBin, null) },
    { name: 'es6_obj_values', errs: checkJsContent('shared/bad.js', 'var v = Object.values({});\n', acornBin, null) },
    { name: 'es6_array_fill', errs: checkJsContent('shared/bad.js', 'var a = new Array(4).fill(0);\n', acornBin, null) },
    { name: 'es6_repeat_trunc', errs: checkJsContent('shared/bad.js', 'var s = "x".repeat(Math.trunc(2.5));\n', acornBin, null) },
    { name: 'es6_weakmap_proxy', errs: checkJsContent('shared/bad.js', 'var w = new WeakMap(); var d = new TextDecoder();\n', acornBin, null) },
    { name: 'build_profile_api7', errs: checkConfigContent('build-profile.json5', '{"app":{"products":[{"name":"default","apiVersion":{"compatible":7,"target":7}}]}}', null) },
  ];
  const missed = cases.filter((c) => c.errs.length === 0).map((c) => c.name);
  if (missed.length > 0) throw new Error(`Negative self-test failed to reject: ${missed.join(', ')}`);
  console.log(JSON.stringify({ ok: true, rejectedCount: cases.length, cases: cases.map((c) => c.name) }));
}

function main(argv) {
  const acornBin = findAcornBin();
  if (argv.includes('--self-test-negatives')) {
    runSelfTestNegatives(acornBin);
    return;
  }
  const files = walkFiles(LITE_ROOT, LITE_ROOT);
  const errors = [];
  const jsFiles = [];
  for (const { rel, full } of files) {
    const ext = path.extname(rel).toLowerCase();
    const base = path.basename(rel).toLowerCase();
    if (ext === '.ets' || ext === '.mc') {
      errors.push(`${rel}: forbidden M14 file inside M13`);
      continue;
    }
    if (ext === '.js') {
      const text = fs.readFileSync(full, 'utf8');
      const bytes = fs.statSync(full).size;
      const lines = text.split(/\r?\n/).length;
      if (bytes >= MAX_JS_BYTES) errors.push(`${rel}: ${bytes} bytes >= ${MAX_JS_BYTES}`);
      if (lines > MAX_JS_LINES) errors.push(`${rel}: ${lines} lines > ${MAX_JS_LINES}`);
      errors.push(...checkJsContent(rel, text, acornBin, full));
      jsFiles.push({ file: rel, bytes, lines, ecma5: 'PASS' });
    } else if (ext === '.hml' || ext === '.css') {
      const text = fs.readFileSync(full, 'utf8');
      errors.push(...checkUiContent(rel, text));
    } else if (base === 'config.json' || base === 'build-profile.json5' || base === 'app.json5') {
      const text = fs.readFileSync(full, 'utf8');
      errors.push(...checkConfigContent(rel, text, full));
    }
  }
  if (errors.length > 0) {
    console.error(JSON.stringify({ ok: false, errors }, null, 2));
    process.exit(1);
  }
  console.log(JSON.stringify({ ok: true, jsCount: jsFiles.length, jsFiles }, null, 2));
}

main(process.argv.slice(2));
