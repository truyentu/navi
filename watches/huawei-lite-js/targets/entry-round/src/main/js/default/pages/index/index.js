'use strict';
// Thin entry-round page wrapper for Round 466*466 frame (cornerRadiusPx: 233).
// Delegates 100% logic to shared/pages/nav_page.js (ES5.1 single-codebase).

var navPage = require('../../../../../../../../shared/pages/nav_page.js');

module.exports = navPage.createLiteNavPage({
  archetype: 'ROUND',
  screenW: 466,
  screenH: 466,
  cornerRadiusPx: 233
});
