import { AppConfig } from '../config/AppConfig';
import { PayloadItem, Track, TrackPoint } from '../model/PayloadModels';
import { GpsPoint } from '../model/RouteInfo';
import { PointRules, TrackSample } from '../viewmodel/TaskModels';
import { pad2, uuidV4 } from '../utils/FormatUtil';
import { DataGenerator } from './DataGenerator';
import { GpsUtil } from './GpsUtil';

export enum LiveRunStage {
  COUNTDOWN = 'COUNTDOWN',
  RUNNING = 'RUNNING',
  PAUSED = 'PAUSED',
  FINISHED = 'FINISHED'
}

export enum GpsSignalLevel {
  SEARCHING = 'SEARCHING',
  STRONG = 'STRONG',
  MEDIUM = 'MEDIUM',
  WEAK = 'WEAK'
}

export function gpsSignalLabel(level: GpsSignalLevel): string {
  switch (level) {
    case GpsSignalLevel.STRONG:
      return 'GPS 强';
    case GpsSignalLevel.MEDIUM:
      return 'GPS 中';
    case GpsSignalLevel.WEAK:
      return 'GPS 弱';
    case GpsSignalLevel.SEARCHING:
    default:
      return 'GPS 搜索中';
  }
}

export class RecordedPoint {
  lonGcj: number;
  latGcj: number;
  timeMs: number;
  step: number;
  segmentIndex: number;

  constructor(lonGcj: number, latGcj: number, timeMs: number, step: number, segmentIndex: number) {
    this.lonGcj = lonGcj;
    this.latGcj = latGcj;
    this.timeMs = timeMs;
    this.step = step;
    this.segmentIndex = segmentIndex;
  }
}

export class RecordedRunSummary {
  startedAtMs: number;
  endedAtMs: number;
  distanceM: number;
  durationSec: number;
  avgPaceSecPerKm: number;
  steps: number;
  caloriesKcal: number;
  points: RecordedPoint[];
  maxJumpM: number;
  defaultRouteName: string;
  ruleIssues: string[];

  constructor(startedAtMs: number, endedAtMs: number, distanceM: number, durationSec: number,
    avgPaceSecPerKm: number, steps: number, caloriesKcal: number, points: RecordedPoint[],
    maxJumpM: number, defaultRouteName: string, ruleIssues: string[]) {
    this.startedAtMs = startedAtMs;
    this.endedAtMs = endedAtMs;
    this.distanceM = distanceM;
    this.durationSec = durationSec;
    this.avgPaceSecPerKm = avgPaceSecPerKm;
    this.steps = steps;
    this.caloriesKcal = caloriesKcal;
    this.points = points;
    this.maxJumpM = maxJumpM;
    this.defaultRouteName = defaultRouteName;
    this.ruleIssues = ruleIssues;
  }

  get isRuleCompliant(): boolean {
    return this.ruleIssues.length === 0;
  }

  get canUpload(): boolean {
    return this.points.length >= 2 && this.distanceM >= 10.0;
  }

  get canSaveRoute(): boolean {
    return this.points.length >= 2 && this.distanceM >= 1.0;
  }

  toTrackSamples(): TrackSample[] {
    const out: TrackSample[] = [];
    for (let i = 0; i < this.points.length; i++) {
      const p = this.points[i];
      out.push(new TrackSample(p.lonGcj, p.latGcj, p.timeMs));
    }
    return out;
  }

  toBd09RouteCoordinates(): GpsPoint[] {
    const out: GpsPoint[] = [];
    for (let i = 0; i < this.points.length; i++) {
      const p = this.points[i];
      out.push(GpsUtil.gcj02ToBd09(p.lonGcj, p.latGcj));
    }
    return out;
  }

  buildUploadPayload(userId: string, rules: PointRules): PayloadItem[] {
    const segKeys: number[] = [];
    const grouped: Map<number, RecordedPoint[]> = new Map<number, RecordedPoint[]>();
    for (let i = 0; i < this.points.length; i++) {
      const pt = this.points[i];
      let arr = grouped.get(pt.segmentIndex);
      if (arr === undefined) {
        arr = [];
        grouped.set(pt.segmentIndex, arr);
        segKeys.push(pt.segmentIndex);
      }
      arr.push(pt);
    }
    segKeys.sort((a: number, b: number) => a - b);

    const tracks: Track[] = [];
    let prevSegLast: RecordedPoint | undefined = undefined;
    for (let sIdx = 0; sIdx < segKeys.length; sIdx++) {
      const rawSegPoints = grouped.get(segKeys[sIdx]);
      if (rawSegPoints === undefined || rawSegPoints.length === 0) {
        continue;
      }
      let segPoints: RecordedPoint[] = rawSegPoints;
      if (prevSegLast !== undefined) {
        const dt = rawSegPoints[0].timeMs - prevSegLast.timeMs;
        const gap = GpsUtil.haversineDistance(
          prevSegLast.latGcj, prevSegLast.lonGcj,
          rawSegPoints[0].latGcj, rawSegPoints[0].lonGcj
        );
        if (dt >= 0 && dt <= 15000 && gap < 150.0) {
          segPoints = [prevSegLast].concat(rawSegPoints);
        }
      }
      let segDist = 0.0;
      for (let i = 1; i < segPoints.length; i++) {
        segDist += GpsUtil.haversineDistance(
          segPoints[i - 1].latGcj, segPoints[i - 1].lonGcj,
          segPoints[i].latGcj, segPoints[i].lonGcj
        );
      }
      const segDuration = Math.max(1, Math.floor((segPoints[segPoints.length - 1].timeMs - segPoints[0].timeMs) / 1000));
      const segPace = segDist >= 1.0 ? segDuration * 1000.0 / segDist : 0.0;
      let state = 0;
      if (segDist < 1.0 || segPace > rules.spmax) {
        state = 1;
      } else if (segPace < rules.spmin) {
        state = 2;
      }

      const trackPoints: TrackPoint[] = [];
      for (let i = 0; i < segPoints.length; i++) {
        const pt = segPoints[i];
        const tp: TrackPoint = {
          latLng: { latitude: pt.latGcj, longitude: pt.lonGcj },
          location: `${RecordedRunSummary.fmtCoord(pt.lonGcj)},${RecordedRunSummary.fmtCoord(pt.latGcj)}`,
          locatetime: pt.timeMs,
          step: pt.step
        };
        trackPoints.push(tp);
      }
      const track: Track = {
        counts: segPoints.length,
        distance: 0.01 + segDist,
        duration: segDuration,
        points: trackPoints,
        status: state === 0 ? 'normal' : 'invalid',
        trid: uuidV4(),
        tstate: state
      };
      tracks.push(track);
      prevSegLast = rawSegPoints[rawSegPoints.length - 1];
    }

    if (this.points.length > 0) {
      const lastPt = this.points[this.points.length - 1];
      const stopPoint: TrackPoint = {
        latLng: { latitude: lastPt.latGcj, longitude: lastPt.lonGcj },
        location: `${RecordedRunSummary.fmtCoord(lastPt.lonGcj)},${RecordedRunSummary.fmtCoord(lastPt.latGcj)}`,
        locatetime: lastPt.timeMs,
        step: lastPt.step
      };
      const stopTrack: Track = {
        counts: 1,
        distance: 0.01,
        duration: 0,
        points: [stopPoint],
        status: 'stop',
        trid: uuidV4(),
        tstate: 0
      };
      tracks.push(stopTrack);
    }

    const runId = rules.id === 6 ? 9 : rules.id;
    const item: PayloadItem = {
      fravg: 0,
      id: runId,
      sid: uuidV4(),
      signpoints: [],
      spavg: this.avgPaceSecPerKm,
      state: '0',
      tracks: tracks,
      userId: userId
    };
    return [item];
  }

  private static fmtCoord(value: number): string {
    return value.toFixed(7).replace(/\.?0+$/, '');
  }
}

export class LiveRunSnapshot {
  stage: LiveRunStage;
  distanceM: number;
  activeElapsedMs: number;
  currentPaceSecPerKm: number | undefined;
  steps: number;
  caloriesKcal: number;
  signalLevel: GpsSignalLevel;
  accuracyM: number | undefined;
  currentPoint: TrackSample | undefined;
  pathSamples: TrackSample[];

  constructor(
    stage: LiveRunStage = LiveRunStage.COUNTDOWN,
    distanceM: number = 0,
    activeElapsedMs: number = 0,
    currentPaceSecPerKm: number | undefined = undefined,
    steps: number = 0,
    caloriesKcal: number = 0,
    signalLevel: GpsSignalLevel = GpsSignalLevel.SEARCHING,
    accuracyM: number | undefined = undefined,
    currentPoint: TrackSample | undefined = undefined,
    pathSamples: TrackSample[] = []
  ) {
    this.stage = stage;
    this.distanceM = distanceM;
    this.activeElapsedMs = activeElapsedMs;
    this.currentPaceSecPerKm = currentPaceSecPerKm;
    this.steps = steps;
    this.caloriesKcal = caloriesKcal;
    this.signalLevel = signalLevel;
    this.accuracyM = accuracyM;
    this.currentPoint = currentPoint;
    this.pathSamples = pathSamples;
  }
}

export class LiveRunRecorder {
  private stage: LiveRunStage = LiveRunStage.COUNTDOWN;
  private startedAtMs: number = 0;
  private activeAccumulatedMs: number = 0;
  private activeSegmentStartClockMs: number = 0;
  private distanceM: number = 0;
  private steps: number = 0;
  private segmentIndex: number = 0;
  private breakSegmentOnNextPoint: boolean = false;

  private lastRawDisplayPoint: TrackSample | undefined = undefined;
  private lastRecordedPoint: RecordedPoint | undefined = undefined;
  private lastAccuracyM: number | undefined = undefined;
  private signalLevel: GpsSignalLevel = GpsSignalLevel.SEARCHING;
  private points: RecordedPoint[] = [];

  beginRunning(nowMs: number = Date.now()): LiveRunSnapshot {
    this.stage = LiveRunStage.RUNNING;
    if (this.startedAtMs === 0) {
      this.startedAtMs = nowMs;
    }
    this.activeSegmentStartClockMs = nowMs;
    if (this.lastRawDisplayPoint !== undefined && this.points.length === 0) {
      const first = new RecordedPoint(
        this.lastRawDisplayPoint.longitude,
        this.lastRawDisplayPoint.latitude,
        nowMs,
        0,
        this.segmentIndex
      );
      this.points.push(first);
      this.lastRecordedPoint = first;
    }
    return this.snapshot(nowMs);
  }

  pause(nowMs: number = Date.now()): LiveRunSnapshot {
    if (this.stage === LiveRunStage.RUNNING) {
      this.activeAccumulatedMs += Math.max(0, nowMs - this.activeSegmentStartClockMs);
      this.stage = LiveRunStage.PAUSED;
      this.breakSegmentOnNextPoint = true;
    }
    return this.snapshot(nowMs);
  }

  resume(nowMs: number = Date.now()): LiveRunSnapshot {
    if (this.stage === LiveRunStage.PAUSED) {
      this.stage = LiveRunStage.RUNNING;
      this.activeSegmentStartClockMs = nowMs;
      this.breakSegmentOnNextPoint = true;
    }
    return this.snapshot(nowMs);
  }

  onLocation(
    lonWgs84: number,
    latWgs84: number,
    accuracyM: number | undefined,
    timestampMs: number = Date.now()
  ): LiveRunSnapshot {
    if (!Number.isFinite(lonWgs84) || !Number.isFinite(latWgs84) ||
      Math.abs(lonWgs84) > 180.0 || Math.abs(latWgs84) > 85.0) {
      return this.snapshot(timestampMs);
    }
    if (accuracyM !== undefined && Number.isFinite(accuracyM) && accuracyM >= 0) {
      this.lastAccuracyM = accuracyM;
      if (accuracyM <= 15) {
        this.signalLevel = GpsSignalLevel.STRONG;
      } else if (accuracyM <= 35) {
        this.signalLevel = GpsSignalLevel.MEDIUM;
      } else {
        this.signalLevel = GpsSignalLevel.WEAK;
      }
    } else {
      this.lastAccuracyM = undefined;
      this.signalLevel = GpsSignalLevel.MEDIUM;
    }

    const gcj = GpsUtil.wgs84ToGcj02(lonWgs84, latWgs84);
    this.lastRawDisplayPoint = new TrackSample(gcj.lon, gcj.lat, timestampMs);

    if (this.stage !== LiveRunStage.RUNNING) {
      return this.snapshot(timestampMs);
    }

    if (this.points.length > 0 && this.lastAccuracyM !== undefined && this.lastAccuracyM > 50) {
      return this.snapshot(timestampMs);
    }

    const prev = this.lastRecordedPoint;
    if (prev === undefined) {
      const first = new RecordedPoint(gcj.lon, gcj.lat, timestampMs, this.steps, this.segmentIndex);
      this.points.push(first);
      this.lastRecordedPoint = first;
      return this.snapshot(timestampMs);
    }

    if (this.breakSegmentOnNextPoint) {
      this.breakSegmentOnNextPoint = false;
      const resumeJump = GpsUtil.haversineDistance(prev.latGcj, prev.lonGcj, gcj.lat, gcj.lon);
      if (resumeJump > 20.0 || this.countSegmentPoints(this.segmentIndex) >= 2) {
        this.segmentIndex += 1;
      }
      const resumed = new RecordedPoint(gcj.lon, gcj.lat, timestampMs, this.steps, this.segmentIndex);
      this.points.push(resumed);
      this.lastRecordedPoint = resumed;
      return this.snapshot(timestampMs);
    }

    const dtMs = timestampMs - prev.timeMs;
    const segDist = GpsUtil.haversineDistance(prev.latGcj, prev.lonGcj, gcj.lat, gcj.lon);
    if (dtMs < 900 && segDist < 2.0) {
      return this.snapshot(timestampMs);
    }
    const dtSec = Math.max(0.5, dtMs / 1000.0);
    const speedMps = segDist / dtSec;
    if (speedMps > 12.0 && segDist > 80.0) {
      return this.snapshot(timestampMs);
    }
    if (segDist < 1.2) {
      if (dtMs >= 3000) {
        const stay = new RecordedPoint(gcj.lon, gcj.lat, timestampMs, this.steps, this.segmentIndex);
        this.points.push(stay);
        this.lastRecordedPoint = stay;
      }
      return this.snapshot(timestampMs);
    }

    this.distanceM += segDist;
    let strideM = 0.72;
    if (speedMps >= 3.8) {
      strideM = 1.08;
    } else if (speedMps >= 2.8) {
      strideM = 0.96;
    } else if (speedMps >= 1.8) {
      strideM = 0.85;
    }
    this.steps += Math.max(1, Math.round(segDist / strideM));
    if (this.countSegmentPoints(this.segmentIndex) >= 180) {
      this.segmentIndex += 1;
    }
    const next = new RecordedPoint(gcj.lon, gcj.lat, timestampMs, this.steps, this.segmentIndex);
    this.points.push(next);
    this.lastRecordedPoint = next;
    return this.snapshot(timestampMs);
  }

  finish(nowMs: number = Date.now()): RecordedRunSummary {
    if (this.stage === LiveRunStage.RUNNING) {
      this.activeAccumulatedMs += Math.max(0, nowMs - this.activeSegmentStartClockMs);
    }
    this.stage = LiveRunStage.FINISHED;
    const endMs = this.startedAtMs > 0 ? nowMs : Date.now();
    const startMs = this.startedAtMs > 0 ? this.startedAtMs : endMs;
    const durationSec = Math.max(0, Math.floor(this.activeAccumulatedMs / 1000));
    const avgPace = (this.distanceM >= 10.0 && durationSec > 0)
      ? Math.round(durationSec * 1000.0 / this.distanceM)
      : 0;
    let maxJump = 0.0;
    for (let i = 1; i < this.points.length; i++) {
      if (this.points[i].segmentIndex !== this.points[i - 1].segmentIndex) {
        continue;
      }
      const d = GpsUtil.haversineDistance(
        this.points[i - 1].latGcj, this.points[i - 1].lonGcj,
        this.points[i].latGcj, this.points[i].lonGcj
      );
      if (d > maxJump) {
        maxJump = d;
      }
    }
    const issues = LiveRunRecorder.evaluateRuleIssues(this.distanceM, avgPace, this.points.length, maxJump);
    const d = new Date(startMs);
    const defaultName = `自由跑 ${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
    return new RecordedRunSummary(
      startMs,
      endMs,
      this.distanceM,
      durationSec,
      avgPace,
      this.steps,
      Math.round((this.distanceM / 1000.0) * 62.0),
      this.points.slice(),
      maxJump,
      defaultName,
      issues
    );
  }

  snapshot(nowMs: number = Date.now()): LiveRunSnapshot {
    let elapsed = 0;
    if (this.stage === LiveRunStage.RUNNING) {
      elapsed = this.activeAccumulatedMs + Math.max(0, nowMs - this.activeSegmentStartClockMs);
    } else if (this.stage === LiveRunStage.PAUSED || this.stage === LiveRunStage.FINISHED) {
      elapsed = this.activeAccumulatedMs;
    }
    const pathSamples: TrackSample[] = [];
    for (let i = 0; i < this.points.length; i++) {
      const p = this.points[i];
      pathSamples.push(new TrackSample(p.lonGcj, p.latGcj, p.timeMs));
    }
    return new LiveRunSnapshot(
      this.stage,
      this.distanceM,
      elapsed,
      this.estimateCurrentPace(nowMs),
      this.steps,
      Math.round((this.distanceM / 1000.0) * 62.0),
      this.signalLevel,
      this.lastAccuracyM,
      this.lastRawDisplayPoint,
      pathSamples
    );
  }

  private countSegmentPoints(segIndex: number): number {
    let count = 0;
    for (let i = 0; i < this.points.length; i++) {
      if (this.points[i].segmentIndex === segIndex) {
        count++;
      }
    }
    return count;
  }

  private estimateCurrentPace(nowMs: number): number | undefined {
    if (this.points.length < 2) {
      return undefined;
    }
    const tail = this.points[this.points.length - 1];
    if (nowMs - tail.timeMs > 12000) {
      return undefined;
    }
    let dist = 0.0;
    let anchor = tail;
    for (let i = this.points.length - 2; i >= 0; i--) {
      const prev = this.points[i];
      if (prev.segmentIndex !== tail.segmentIndex) {
        break;
      }
      dist += GpsUtil.haversineDistance(prev.latGcj, prev.lonGcj, anchor.latGcj, anchor.lonGcj);
      anchor = prev;
      if (dist >= 25.0 || tail.timeMs - prev.timeMs >= 15000) {
        break;
      }
    }
    const dtSec = (tail.timeMs - anchor.timeMs) / 1000.0;
    if (dist < 6.0 || dtSec <= 0.5) {
      return undefined;
    }
    const pace = Math.round(dtSec * 1000.0 / dist);
    return Math.min(Math.max(pace, 90), 1800);
  }

  static evaluateRuleIssues(
    distanceM: number,
    avgPaceSecPerKm: number,
    pointCount: number,
    maxJumpM: number
  ): string[] {
    const issues: string[] = [];
    if (pointCount < 2) {
      issues.push('定位采样点不足 2 个，无法构成有效轨迹');
    }
    if (distanceM < AppConfig.MIN_DISTANCE_KM * 1000.0) {
      issues.push(`有效距离 ${(distanceM / 1000.0).toFixed(2)} km，不足学校最低 ${AppConfig.MIN_DISTANCE_KM.toFixed(2)} km 要求`);
    }
    if (avgPaceSecPerKm <= 0 || avgPaceSecPerKm < AppConfig.MIN_PACE_SEC || avgPaceSecPerKm > AppConfig.MAX_PACE_SEC) {
      issues.push('平均配速不在学校要求的 3\'00"–9\'00"/km 区间内');
    }
    if (maxJumpM > DataGenerator.JUMP_THRESHOLD_M) {
      issues.push(`存在 ${Math.round(maxJumpM)} m GPS 跳段（超过 150 m 阈值）`);
    }
    return issues;
  }
}
