'use strict';
// Clean-room offline Vietnamese Lunar Calendar (UTC+7) using compact bit-packed table (2024-2035).
// Commercial-safe, zero trigonometry, < 0.01 ms lookup, cached per VN calendar day.

var VN_TZ_OFFSET_MS = 7 * 3600 * 1000;
var DAY_MS = 86400000;

// Each entry: [lunarYear, tetSolarMonth, tetSolarDay, leapMonth(0=none), month30Bitmask]
// Bit i (0-indexed) = 1 means month slot i has 30 days, else 29 days.
// Verified against UTC+7 Vietnam Tet dates (2024-02-10 .. 2036-01-28).
var VN_LUNAR_TABLE = [
  [2024, 2, 10, 0, 0x06D2],
  [2025, 1, 29, 6, 0x0EA5],
  [2026, 2, 17, 0, 0x0725],
  [2027, 2, 6, 0, 0x064B],
  [2028, 1, 26, 5, 0x0C97],
  [2029, 2, 13, 0, 0x0CAB],
  [2030, 2, 3, 0, 0x055A],
  [2031, 1, 23, 3, 0x0AD6],
  [2032, 2, 11, 0, 0x0B69],
  [2033, 1, 31, 11, 0x1752],
  [2034, 2, 19, 0, 0x0B52],
  [2035, 2, 8, 0, 0x0B25]
];

var TABLE_STARTS = VN_LUNAR_TABLE.map(function (row) {
  return Math.floor(Date.UTC(row[0], row[1] - 1, row[2]) / DAY_MS);
});

var cachedDayKey = '';
var cachedLine = '';

function solarDayIndex(yy, mm, dd) {
  return Math.floor(Date.UTC(yy, mm - 1, dd) / DAY_MS);
}

function solarToLunar(yy, mm, dd) {
  var target = solarDayIndex(yy, mm, dd);
  if (target < TABLE_STARTS[0]) return null;

  var idx = TABLE_STARTS.length - 1;
  for (var i = 0; i < TABLE_STARTS.length; i += 1) {
    if (target >= TABLE_STARTS[i]) idx = i;
  }

  var row = VN_LUNAR_TABLE[idx];
  var offset = target - TABLE_STARTS[idx];
  var leapMonth = row[3];
  var mask = row[4];
  var slotCount = leapMonth > 0 ? 13 : 12;

  var monthNum = 1;
  var isLeap = false;
  for (var slot = 0; slot < slotCount; slot += 1) {
    var len = (mask & (1 << slot)) ? 30 : 29;
    if (offset < len) {
      return { day: offset + 1, month: monthNum, year: row[0], leap: isLeap };
    }
    offset -= len;
    if (leapMonth > 0 && monthNum === leapMonth && !isLeap) {
      isLeap = true;
    } else {
      isLeap = false;
      monthNum += 1;
    }
  }
  return null;
}

function formatLunarIdleLine(dateObj) {
  var d = dateObj instanceof Date ? dateObj : new Date();
  var ms = d.getTime();
  if (typeof ms !== 'number' || ms !== ms) return 'ÂL --/--';

  var vn = new Date(ms + VN_TZ_OFFSET_MS);
  var yy = vn.getUTCFullYear();
  var mm = vn.getUTCMonth() + 1;
  var dd = vn.getUTCDate();
  var dayKey = yy + '-' + mm + '-' + dd;
  if (dayKey === cachedDayKey && cachedLine) return cachedLine;

  var lunar = solarToLunar(yy, mm, dd);
  var text = lunar
    ? 'ÂL ' + (lunar.day <= 10 ? 'Mùng ' + lunar.day : String(lunar.day)) + '/' + lunar.month + (lunar.leap ? 'N' : '')
    : 'ÂL --/--';
  cachedDayKey = dayKey;
  cachedLine = text;
  return text;
}

module.exports = {
  solarToLunar: solarToLunar,
  formatLunarIdleLine: formatLunarIdleLine
};
