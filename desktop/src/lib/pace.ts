export const MIN_PACE_SEC = 180; // 3'00"/km (最快)
export const MAX_PACE_SEC = 540; // 9'00"/km (最慢)
export const DEFAULT_PACE_MIN_SEC = 270; // 4'30"/km
export const DEFAULT_PACE_MAX_SEC = 360; // 6'00"/km
export const PACE_STEP_SEC = 5;
export const MIN_PACE_SPAN_SEC = 15;

export function formatPace(sec: number): string {
  const clamped = Math.round(Math.max(MIN_PACE_SEC, Math.min(MAX_PACE_SEC, sec)));
  const minutes = Math.floor(clamped / 60);
  const seconds = clamped % 60;
  return `${minutes}'${String(seconds).padStart(2, '0')}"`;
}

/** 将配速（秒/公里）映射到 0（最慢 9'00"）.. 1（最快 3'00"）的速率归一化值。 */
export function paceSpeedRatio(sec: number): number {
  return Math.max(0, Math.min(1, (MAX_PACE_SEC - sec) / (MAX_PACE_SEC - MIN_PACE_SEC)));
}

/** 根据速率比例在淡蓝（慢）→ 交大主蓝 → 深蓝（快）之间平滑插值，与主色调保持一致。 */
export function paceColorAtRatio(ratio: number, dark: boolean): string {
  const t = Math.max(0, Math.min(1, ratio));
  // 浅色模式：淡天蓝 #89b4f8 → 交大蓝 #2b5ea7 → 深邃蓝 #123e82
  // 深色模式：淡冰蓝 #c4dcff → 主色蓝 #7dafff → 深钴蓝 #2f6bd0
  const stops: [number, [number, number, number]][] = dark
    ? [
        [0, [196, 220, 255]],
        [0.5, [125, 175, 255]],
        [1, [47, 107, 208]],
      ]
    : [
        [0, [137, 180, 248]],
        [0.5, [43, 94, 167]],
        [1, [18, 62, 130]],
      ];
  let [t0, c0] = stops[0];
  let [t1, c1] = stops[stops.length - 1];
  for (let i = 0; i < stops.length - 1; i++) {
    if (t >= stops[i][0] && t <= stops[i + 1][0]) {
      [t0, c0] = stops[i];
      [t1, c1] = stops[i + 1];
      break;
    }
  }
  const f = t1 === t0 ? 0 : (t - t0) / (t1 - t0);
  const r = Math.round(c0[0] + (c1[0] - c0[0]) * f);
  const g = Math.round(c0[1] + (c1[1] - c0[1]) * f);
  const b = Math.round(c0[2] + (c1[2] - c0[2]) * f);
  return `rgb(${r}, ${g}, ${b})`;
}

export function paceZoneLabel(paceMinSec: number, paceMaxSec: number): string {
  const avg = (paceMinSec + paceMaxSec) / 2;
  if (avg <= 230) return '竞速冲刺';
  if (avg <= 290) return '节奏进阶';
  if (avg <= 375) return '有氧巡航';
  return '轻松慢跑';
}

export function estimateDurationText(distanceKm: number, paceMinSec: number, paceMaxSec: number): string | null {
  if (!Number.isFinite(distanceKm) || distanceKm <= 0) return null;
  const minMin = Math.max(1, Math.round((distanceKm * paceMinSec) / 60));
  const maxMin = Math.max(minMin, Math.round((distanceKm * paceMaxSec) / 60));
  return minMin === maxMin ? `约 ${minMin} 分钟` : `约 ${minMin}–${maxMin} 分钟`;
}
