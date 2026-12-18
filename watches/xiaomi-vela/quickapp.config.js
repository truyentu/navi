'use strict';
// Single-codebase Xiaomi Vela QuickApp config (Band 9 CAPSULE & Band 9 Pro BANDPRO).

var ConditionalCompilationWebpackPlugin = require('conditional-compilation-webpack-plugin');

var TARGET_CONFIGS = {
  CAPSULE: {
    target: 'CAPSULE',
    manifestPath: 'targets/capsule/manifest.json',
    artifactName: 'capsule.rpk',
    designWidth: 192,
    screenWidth: 192,
    screenHeight: 490,
    dpr: 1.0,
    partialViewportPortrait: [176, 200],
    partialViewportLandscape: [148, 172],
    maxPngBytes: 2500
  },
  BANDPRO: {
    target: 'BANDPRO',
    manifestPath: 'targets/band-pro/manifest.json',
    artifactName: 'band-pro.rpk',
    designWidth: 336,
    screenWidth: 336,
    screenHeight: 480,
    dpr: 2.1,
    partialViewportPortrait: [200, 200],
    partialViewportLandscape: [172, 172],
    maxPngBytes: 2500
  }
};

function resolveTarget(rawTarget) {
  var key = String(rawTarget || process.env.TARGET || 'CAPSULE').toUpperCase();
  if (!TARGET_CONFIGS[key]) {
    throw new Error('Unsupported Xiaomi Vela TARGET: ' + key + ' (allowed: CAPSULE, BANDPRO)');
  }
  return TARGET_CONFIGS[key];
}

var activeTarget = resolveTarget(process.env.TARGET);
var enableJsc = process.env.VELA_ENABLE_JSC !== '0';

module.exports = {
  cli: {
    'enable-jsc': enableJsc
  },
  webpack: {
    plugins: [
      new ConditionalCompilationWebpackPlugin()
    ]
  },
  naviTarget: activeTarget,
  TARGET_CONFIGS: TARGET_CONFIGS,
  resolveTarget: resolveTarget
};
