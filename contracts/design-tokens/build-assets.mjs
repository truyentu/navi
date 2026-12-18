#!/usr/bin/env node
// Deterministic zero-dependency asset & layout token generator for navi2 watches.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const CONTRACTS_ROOT = path.resolve(HERE, '..');
const TOKENS_PATH = path.join(HERE, 'tokens.json');
const HEX_RE = /^#[0-9A-Fa-f]{6}$/;
const REQ_COLORS = [
  'bg_oled_black', 'state_cruise_cyan', 'state_prepare_amber', 'state_turn_green', 'state_alert_red',
];

function assertHex(label, value) {
  if (typeof value !== 'string' || !HEX_RE.test(value)) {
    throw new Error(`Invalid hex color for ${label}: ${value}`);
  }
}

function validateTokens(tok) {
  const reqArchetypes = ['ROUND', 'RECT', 'CAPSULE', 'LANDSCAPE_MOUNT'];
  const actualArch = Object.keys(tok.archetypes || {});
  if (reqArchetypes.some((k) => !actualArch.includes(k))) {
    throw new Error(`Missing required archetypes: expected ${reqArchetypes.join(',')}`);
  }
  assertHex('LANDSCAPE_MOUNT.capsule_hud_solid_bg', tok.archetypes.LANDSCAPE_MOUNT.capsule_hud_solid_bg);
  for (const k of ['ROUND', 'RECT', 'CAPSULE']) {
    if (!Number.isFinite(tok.archetypes[k]?.w_ref) || tok.archetypes[k].w_ref <= 0) {
      throw new Error(`Invalid w_ref for archetype ${k}`);
    }
  }
  const maneuvers = tok.icons?.maneuver || [];
  const alerts = tok.icons?.alert || [];
  if (maneuvers.length !== 16 || alerts.length !== 6) {
    throw new Error(`Expected 16 maneuver + 6 alert icons, got ${maneuvers.length}+${alerts.length}`);
  }
  const mIds = maneuvers.map((m) => m.maneuver_id);
  for (let i = 0; i < 16; i += 1) {
    if (!mIds.includes(i)) throw new Error(`Missing maneuver_id ${i}`);
  }
  const allIcons = [...maneuvers, ...alerts];
  if (new Set(allIcons.map((i) => i.id)).size !== allIcons.length) {
    throw new Error('Duplicate icon IDs in tokens.json');
  }
  for (const icon of allIcons) {
    if (typeof icon.svg_path !== 'string' || icon.svg_path.trim().length < 4) {
      throw new Error(`Invalid svg_path for icon ${icon.id}`);
    }
  }
  for (const reqC of REQ_COLORS) assertHex(reqC, tok.colors?.[reqC]);
  for (const [k, v] of Object.entries(tok.colors || {})) {
    for (const c of Array.isArray(v) ? v : [v]) assertHex(k, c);
  }
  if (!Number.isFinite(tok.typography?.clock_px?.default) || tok.typography.clock_px.default < 24) {
    throw new Error('Default clock_px must be >= 24px');
  }
  if (!Number.isFinite(tok.typography?.line_height_vn_pct) || tok.typography.line_height_vn_pct < 120) {
    throw new Error('line_height_vn_pct must be >= 120');
  }
  return { maneuvers, alerts };
}

function emitEs5Js(tok) {
  const payload = JSON.stringify({
    rotations_deg: tok.rotations_deg,
    watch_styles: tok.watch_styles,
    archetypes: tok.archetypes,
    colors: tok.colors,
    typography: tok.typography,
  }).replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029');
  return [
    '/* Auto-generated from contracts/design-tokens/tokens.json (ES5.1 safe) */',
    'var NAVI_DESIGN_TOKENS = ' + payload + ';',
    'if (typeof module !== "undefined" && module.exports) {',
    '  module.exports = NAVI_DESIGN_TOKENS;',
    '}',
    '',
  ].join('\n');
}

function emitArkTs(tok) {
  return [
    '// Auto-generated from contracts/design-tokens/tokens.json',
    `export const BG_OLED_BLACK: string = "${tok.colors.bg_oled_black}";`,
    `export const STATE_CRUISE_CYAN: string = "${tok.colors.state_cruise_cyan}";`,
    `export const STATE_PREPARE_AMBER: string = "${tok.colors.state_prepare_amber}";`,
    `export const STATE_TURN_GREEN: string = "${tok.colors.state_turn_green}";`,
    `export const STATE_ALERT_RED: string = "${tok.colors.state_alert_red}";`,
    `export const CLOCK_DEFAULT_PX: number = ${tok.typography.clock_px.default};`,
    `export const LINE_HEIGHT_VN_PCT: number = ${tok.typography.line_height_vn_pct};`,
    '',
  ].join('\n');
}

function emitMonkeyC(tok) {
  const hexInt = (h) => '0x' + h.slice(1).toUpperCase();
  return [
    '// Auto-generated from contracts/design-tokens/tokens.json',
    'module NaviDesignTokens {',
    `  const BG_OLED_BLACK = ${hexInt(tok.colors.bg_oled_black)};`,
    `  const STATE_CRUISE_CYAN = ${hexInt(tok.colors.state_cruise_cyan)};`,
    `  const STATE_PREPARE_AMBER = ${hexInt(tok.colors.state_prepare_amber)};`,
    `  const STATE_TURN_GREEN = ${hexInt(tok.colors.state_turn_green)};`,
    `  const STATE_ALERT_RED = ${hexInt(tok.colors.state_alert_red)};`,
    `  const ROUND_W_REF = ${tok.archetypes.ROUND.w_ref};`,
    `  const RECT_W_REF = ${tok.archetypes.RECT.w_ref};`,
    '}',
    '',
  ].join('\n');
}

function renderSvg(svgPath) {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#FFFFFF" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="${svgPath}"/></svg>\n`;
}

function buildManifest(tok, maneuvers, alerts) {
  const navBuckets = tok.asset_buckets.nav_px;
  const alertPx = tok.asset_buckets.alert_px;
  return {
    schema_version: tok.schema_version,
    total_icons: maneuvers.length + alerts.length,
    nav_buckets_px: navBuckets,
    alert_px: alertPx,
    vn_bitmap_font: tok.asset_buckets.vn_bitmap_font,
    assets: [
      ...maneuvers.map((m) => ({
        id: m.id, kind: 'maneuver', maneuver_id: m.maneuver_id,
        svg_file: `icons-svg/${m.id}.svg`, svg_path: m.svg_path, png_sizes: navBuckets,
      })),
      ...alerts.map((a) => ({
        id: a.id, kind: 'alert', wire_ref: a.wire_ref,
        svg_file: `icons-svg/${a.id}.svg`, svg_path: a.svg_path, png_sizes: [alertPx],
      })),
    ],
  };
}

function resolveSafeOutDir(raw) {
  if (!raw || raw.startsWith('-')) throw new Error('Invalid --out-dir value');
  const resolved = path.resolve(raw);
  const relToContracts = path.relative(CONTRACTS_ROOT, resolved);
  if (relToContracts === '' || (!relToContracts.startsWith('..') && !path.isAbsolute(relToContracts))) {
    throw new Error('Refusing to write generated assets inside frozen contracts/ directory');
  }
  return resolved;
}

function main(argv) {
  const tok = JSON.parse(fs.readFileSync(TOKENS_PATH, 'utf8'));
  const { maneuvers, alerts } = validateTokens(tok);
  const totalIcons = maneuvers.length + alerts.length;
  const outIdx = argv.indexOf('--out-dir');
  if (argv.includes('--check') && outIdx === -1) {
    console.log(JSON.stringify({ ok: true, archetypes: Object.keys(tok.archetypes).length, total_icons: totalIcons }));
    return;
  }
  if (outIdx === -1) throw new Error('Usage: node build-assets.mjs --check | --out-dir <dir>');
  const outDir = resolveSafeOutDir(argv[outIdx + 1]);
  const svgDir = path.join(outDir, 'icons-svg');
  fs.mkdirSync(svgDir, { recursive: true });
  for (const icon of [...maneuvers, ...alerts]) {
    fs.writeFileSync(path.join(svgDir, `${icon.id}.svg`), renderSvg(icon.svg_path), 'utf8');
  }
  fs.writeFileSync(path.join(outDir, 'tokens_es5.js'), emitEs5Js(tok), 'utf8');
  fs.writeFileSync(path.join(outDir, 'tokens_arkts.ets'), emitArkTs(tok), 'utf8');
  fs.writeFileSync(path.join(outDir, 'tokens_monkeyc.mc'), emitMonkeyC(tok), 'utf8');
  const manifest = buildManifest(tok, maneuvers, alerts);
  fs.writeFileSync(path.join(outDir, 'asset_manifest.json'), JSON.stringify(manifest, null, 2) + '\n', 'utf8');
  console.log(JSON.stringify({ ok: true, out_name: path.basename(outDir), total_icons: manifest.total_icons }));
}

main(process.argv.slice(2));
