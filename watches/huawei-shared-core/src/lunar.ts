// Clean-room offline Vietnamese Lunar Calendar (UTC+7, 2024-2035), ES5.1 & ArkTS safe.
// Zero external dependencies, zero trigonometry, cached per VN calendar day.

export interface LunarDate {
  day: number;
  month: number;
  year: number;
  leap: boolean;
}

const VN_TZ_OFFSET_MS = 7 * 3600 * 1000;
const DAY_MS = 86400000;

// [lunarYear, tetMonth, tetDay, leapMonth(0=none), month30Bitmask]
const VN_LUNAR_TABLE: number[][] = [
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

function solarDayIndex(yy: number, mm: number, dd: number): number {
  return Math.floor(Date.UTC(yy, mm - 1, dd) / DAY_MS);
}

const TABLE_STARTS: number[] = [];
for (let i = 0; i < VN_LUNAR_TABLE.length; i += 1) {
  TABLE_STARTS.push(solarDayIndex(VN_LUNAR_TABLE[i][0], VN_LUNAR_TABLE[i][1], VN_LUNAR_TABLE[i][2]));
}

let cachedDayKey = '';
let cachedLine = '';

export function solarToLunar(yy: number, mm: number, dd: number): LunarDate | null {
  const target = solarDayIndex(yy, mm, dd);
  if (target < TABLE_STARTS[0]) return null;

  let idx = TABLE_STARTS.length - 1;
  for (let i = 0; i < TABLE_STARTS.length; i += 1) {
    if (target >= TABLE_STARTS[i]) idx = i;
  }

  const row = VN_LUNAR_TABLE[idx];
  let offset = target - TABLE_STARTS[idx];
  const leapMonth = row[3];
  const mask = row[4];
  const slotCount = leapMonth > 0 ? 13 : 12;

  let monthNum = 1;
  let isLeap = false;
  for (let slot = 0; slot < slotCount; slot += 1) {
    const len = (mask & (1 << slot)) ? 30 : 29;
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

export function formatLunarIdleLine(utcEpochMs: number): string {
  if (typeof utcEpochMs !== 'number' || !isFinite(utcEpochMs)) return 'ÂL --/--';
  const vn = new Date(utcEpochMs + VN_TZ_OFFSET_MS);
  const yy = vn.getUTCFullYear();
  const mm = vn.getUTCMonth() + 1;
  const dd = vn.getUTCDate();
  const dayKey = String(yy) + '-' + String(mm) + '-' + String(dd);
  if (dayKey === cachedDayKey && cachedLine.length > 0) return cachedLine;

  const lunar = solarToLunar(yy, mm, dd);
  const text = lunar
    ? 'ÂL ' + (lunar.day <= 10 ? 'Mùng ' + String(lunar.day) : String(lunar.day)) +
      '/' + String(lunar.month) + (lunar.leap ? 'N' : '')
    : 'ÂL --/--';
  cachedDayKey = dayKey;
  cachedLine = text;
  return text;
}
