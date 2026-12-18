#!/usr/bin/env node
// Deterministic DevEco Studio 3.1 FA Model bundle packager for Huawei Lite Wearable (M13).
// Runs verify-es5.mjs first, validates entry-rect (408*480) & entry-round (466*466) manifests
// and $media:icon resources, and packages self-contained ES5.1 sources + filtered tokens/SVGs
// (0 .ets/.mc) into reproducible unsigned bundle zips in watches/huawei-lite-js/dist/.
// Note: Final signed .hap/.app compilation requires DevEco Studio 3.1 IDE + Huawei Enterprise cert (Wave 2 PoC-H2).
import { execFileSync, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const LITE_ROOT = path.resolve(HERE, '..');
const REPO_ROOT = path.resolve(LITE_ROOT, '..', '..');
const VERIFY_SCRIPT = path.join(HERE, 'verify-es5.mjs');
const DIST_DIR = path.join(LITE_ROOT, 'dist');

const TARGETS = [
  { name: 'entry-rect', outZip: 'entry-rect-408x480-unsigned-bundle.zip', expectedWin: '408*480', expectedWidth: 408 },
  { name: 'entry-round', outZip: 'entry-round-466x466-unsigned-bundle.zip', expectedWin: '466*466', expectedWidth: 466 },
];

const REPO_PAGE_IMPORT = "'../../../../../../../../shared/pages/nav_page.js'";
const STAGED_PAGE_IMPORT = "'../../shared/pages/nav_page.js'";

function validateTargetConfig(target) {
  const mainDir = path.join(LITE_ROOT, 'targets', target.name, 'src', 'main');
  const cfgPath = path.join(mainDir, 'config.json');
  const cfg = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
  if (cfg.app?.apiVersion?.compatible !== 6 || cfg.app?.apiVersion?.target !== 6) {
    throw new Error(`${target.name}: apiVersion must be compatible=6, target=6`);
  }
  const win = cfg.module?.distroFilter?.screenWindow?.value || [];
  if (win.length !== 1 || win[0] !== target.expectedWin) {
    throw new Error(`${target.name}: expected screenWindow [${target.expectedWin}], got ${JSON.stringify(win)}`);
  }
  if (cfg.module?.js?.[0]?.window?.designWidth !== target.expectedWidth) {
    throw new Error(`${target.name}: designWidth mismatch`);
  }
  const iconPath = path.join(mainDir, 'resources', 'base', 'media', 'icon.png');
  if (!fs.existsSync(iconPath)) {
    throw new Error(`${target.name}: missing $media:icon at ${iconPath}`);
  }
}

function resolvePythonBin() {
  const candidates = [];
  if (process.env.PYTHON) candidates.push(process.env.PYTHON);
  candidates.push('python3', 'python');
  for (const cmd of candidates) {
    const res = spawnSync(cmd, ['-c', 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)'], { stdio: 'ignore' });
    if (res && res.status === 0) return cmd;
  }
  throw new Error('Missing Python 3 interpreter (tried PYTHON, python3, python)');
}

function buildDeterministicZipDirect(targetDir, sharedDir, outZip) {
  const pythonBin = resolvePythonBin();
  const py = [
    'import os, sys, zipfile',
    'target_dir, shared_dir, out_zip, old_imp, new_imp = sys.argv[1:6]',
    'TEXT_EXTS = (".js", ".json", ".json5", ".hml", ".css", ".svg", ".txt", ".md")',
    'entries = []',
    'def collect(root_dir, prefix):',
    '    for root, dirs, files in os.walk(root_dir):',
    '        dirs.sort()',
    '        for fn in sorted(files):',
    '            if fn.endswith((".ets", ".mc")):',
    '                raise RuntimeError("Forbidden M14 artifact: " + fn)',
    '            full = os.path.join(root, fn)',
    '            rel = os.path.relpath(full, root_dir).replace(os.sep, "/")',
    '            arc = (prefix + "/" + rel) if prefix else rel',
    '            entries.append((arc, full))',
    'collect(target_dir, "")',
    'collect(shared_dir, "src/main/js/default/shared")',
    'entries.sort(key=lambda x: x[0])',
    'rewritten = False',
    'has_icon = False',
    'with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_STORED) as zf:',
    '    for arc, full in entries:',
    '        info = zipfile.ZipInfo(arc, date_time=(2026, 12, 18, 0, 0, 0))',
    '        info.create_system = 3',
    '        info.create_version = 20',
    '        info.extract_version = 20',
    '        info.compress_type = zipfile.ZIP_STORED',
    '        info.external_attr = 0o644 << 16',
    '        with open(full, "rb") as fh:',
    '            raw = fh.read()',
    '        if arc.lower().endswith(TEXT_EXTS):',
    '            raw = raw.replace(b"\\r\\n", b"\\n")',
    '        if arc == "src/main/resources/base/media/icon.png":',
    '            if not raw.startswith(b"\\x89PNG\\r\\n\\x1a\\n"):',
    '                raise RuntimeError("Invalid PNG header for icon.png")',
    '            has_icon = True',
    '        if arc == "src/main/js/default/pages/index/index.js":',
    '            txt = raw.decode("utf-8")',
    '            if old_imp not in txt:',
    '                raise RuntimeError("Unexpected index.js import path")',
    '            raw = txt.replace(old_imp, new_imp).encode("utf-8")',
    '            rewritten = True',
    '        zf.writestr(info, raw)',
    'if not rewritten:',
    '    raise RuntimeError("Missing pages/index/index.js")',
    'if not has_icon:',
    '    raise RuntimeError("Missing src/main/resources/base/media/icon.png")',
  ].join('\n');
  execFileSync(pythonBin, [
    '-c', py, targetDir, sharedDir, outZip, REPO_PAGE_IMPORT, STAGED_PAGE_IMPORT,
  ], { stdio: 'pipe' });
}

function sha256File(filePath) {
  return crypto.createHash('sha256').update(fs.readFileSync(filePath)).digest('hex');
}

function main() {
  execFileSync(process.execPath, [VERIFY_SCRIPT], { cwd: LITE_ROOT, stdio: ['ignore', 'ignore', 'inherit'] });
  fs.mkdirSync(DIST_DIR, { recursive: true });
  const results = [];
  const sharedDir = path.join(LITE_ROOT, 'shared');

  for (const target of TARGETS) {
    validateTargetConfig(target);
    const targetDir = path.join(LITE_ROOT, 'targets', target.name);
    const outZip = path.join(DIST_DIR, target.outZip);
    buildDeterministicZipDirect(targetDir, sharedDir, outZip);
    results.push({
      target: target.name,
      relPath: path.relative(REPO_ROOT, outZip).replace(/\\/g, '/'),
      bytes: fs.statSync(outZip).size,
      sha256: sha256File(outZip),
    });
  }
  console.log(JSON.stringify({ ok: true, bundles: results }, null, 2));
}

main();
