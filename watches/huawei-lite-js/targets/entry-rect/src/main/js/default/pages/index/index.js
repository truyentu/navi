'use strict';
// Thin entry-rect page wrapper for Anchor Watch Fit 5 (408*480, cornerRadiusPx: 68).
// Delegates 100% logic to shared/pages/nav_page.js (ES5.1 single-codebase).

var navPage = require('../../../../../../../../shared/pages/nav_page.js');

module.exports = navPage.createLiteNavPage({
  archetype: 'RECT',
  screenW: 408,
  screenH: 480,
  cornerRadiusPx: 68
});
