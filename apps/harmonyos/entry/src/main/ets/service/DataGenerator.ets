import { GpsPoint } from '../model/RouteInfo';
import { GpsUtil } from './GpsUtil';
import { TrackPoint, Track, PayloadItem } from '../model/PayloadModels';
import { uuidV4 } from '../utils/FormatUtil';
import { LogLevel, PointRules, RunOutcome, TrackSample } from '../viewmodel/TaskModels';
// Research simulation v2. These parameters are model assumptions, not device identification.
class Noise {
    private state: number;
    constructor(seed: number) { this.state = ((Math.trunc(seed) % 2147483646) + 2147483646) % 2147483646 + 1; }
    unit(): number { this.state = this.state * 48271 % 2147483647; return this.state / 2147483647; }
    range(lo: number, hi: number): number { return lo + (hi - lo) * this.unit(); }
    normal(): number { return Math.sqrt(-2 * Math.log(this.unit())) * Math.cos(2 * Math.PI * this.unit()); }
}
class XY {
    x: number;
    y: number;
    constructor(x: number, y: number) { this.x = x; this.y = y; }
    mix(b: XY, f: number): XY { return new XY(this.x + (b.x - this.x) * f, this.y + (b.y - this.y) * f); }
    distance(b: XY): number { return Math.hypot(b.x - this.x, b.y - this.y); }
}
class MotionPath {
    vertices: XY[];
    cumulative: number[];
    length: number;
    constructor(input: XY[], radius: number) {
        const raw = input.slice();
        if (raw[0].distance(raw[raw.length - 1]) < 0.01) {
            raw.pop();
        }
        const rounded: XY[] = [];
        for (let i = 0; i < raw.length; i++) {
            const a = raw[(i + raw.length - 1) % raw.length];
            const b = raw[i];
            const c = raw[(i + 1) % raw.length];
            const ab = a.distance(b);
            const bc = b.distance(c);
            const dot = ((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (ab * bc);
            if (dot < Math.cos(Math.PI / 12) && dot > -0.98) {
                const trim = Math.min(radius, ab * 0.45, bc * 0.45);
                const pre = b.mix(a, trim / ab);
                const post = b.mix(c, trim / bc);
                for (let k = 0; k <= 8; k++) {
                    const f = k / 8;
                    rounded.push(pre.mix(b, f).mix(b.mix(post, f), f));
                }
            }
            else {
                rounded.push(b);
            }
        }
        rounded.push(rounded[0]);
        const clean: XY[] = [rounded[0]];
        for (let i = 1; i < rounded.length; i++) {
            if (clean[clean.length - 1].distance(rounded[i]) > 0.001) {
                clean.push(rounded[i]);
            }
        }
        const acc: number[] = [0];
        for (let i = 1; i < clean.length; i++) {
            acc.push(acc[acc.length - 1] + clean[i - 1].distance(clean[i]));
        }
        this.vertices = clean;
        this.cumulative = acc;
        this.length = acc[acc.length - 1];
        if (this.length < 1) {
            throw new Error('路线长度不足 1 m');
        }
    }
    at(position: number): XY {
        const s = ((position % this.length) + this.length) % this.length;
        let lo = 0;
        let hi = this.cumulative.length;
        while (lo < hi) {
            const mid = Math.floor((lo + hi) / 2);
            if (this.cumulative[mid] <= s) {
                lo = mid + 1;
            }
            else {
                hi = mid;
            }
        }
        const i = Math.max(0, Math.min(lo - 1, this.vertices.length - 2));
        return this.vertices[i].mix(this.vertices[i + 1], (s - this.cumulative[i]) / (this.cumulative[i + 1] - this.cumulative[i]));
    }
    tangent(s: number, dir: number): XY {
        const a = this.at(s - dir * 0.5);
        const b = this.at(s + dir * 0.5);
        const d = a.distance(b);
        if (d >= 0.2) {
            return new XY((b.x - a.x) / d, (b.y - a.y) / d);
        }
        const wrapped = ((s % this.length) + this.length) % this.length;
        let lo = 0;
        let hi = this.cumulative.length;
        while (lo < hi) {
            const mid = Math.floor((lo + hi) / 2);
            if (this.cumulative[mid] <= wrapped) {
                lo = mid + 1;
            }
            else {
                hi = mid;
            }
        }
        const i = Math.max(0, Math.min(lo - 1, this.vertices.length - 2));
        const p0 = this.vertices[i];
        const p1 = this.vertices[i + 1];
        const segD = Math.max(p0.distance(p1), 1e-9);
        return new XY(dir * (p1.x - p0.x) / segD, dir * (p1.y - p0.y) / segD);
    }
}
class Sample {
    p: GpsPoint;
    time: number;
    step: number;
    state: number = 0;
    constructor(p: GpsPoint, time: number, step: number) { this.p = p; this.time = time; this.step = step; }
}
export class DataGenerator {
    static readonly JUMP_THRESHOLD_M: number = 150;
    static correct(coordinates: GpsPoint[]): GpsPoint[] {
        const result: GpsPoint[] = [];
        for (let i = 0; i < coordinates.length; i++) {
            const x = coordinates[i].lon - 0.0065;
            const y = coordinates[i].lat - 0.006;
            const xpi = Math.PI * 3000 / 180;
            const z = Math.hypot(x, y) - 0.00002 * Math.sin(y * xpi);
            const theta = Math.atan2(y, x) - 0.000003 * Math.cos(x * xpi);
            result.push(new GpsPoint(z * Math.cos(theta), z * Math.sin(theta)));
        }
        return result;
    }
    private static distance(a: GpsPoint, b: GpsPoint): number { return GpsUtil.haversineDistance(a.lat, a.lon, b.lat, b.lon); }
    static routeDistance(coordinates: GpsPoint[]): number {
        let d = 0;
        for (let i = 1; i < coordinates.length; i++) {
            d += DataGenerator.distance(coordinates[i - 1], coordinates[i]);
        }
        return d;
    }
    static correctedRouteDistance(coordinates: GpsPoint[]): number { return DataGenerator.routeDistance(DataGenerator.correct(coordinates)); }
    private static clamp(v: number, lo: number, hi: number): number { return Math.min(Math.max(v, lo), hi); }
    private static classify(samples: Sample[], rules: PointRules): number {
        if (samples.length < 3) {
            return 0;
        }
        const from = Math.max(0, samples.length - 20);
        let d = 0;
        for (let i = from + 1; i < samples.length; i++) {
            d += DataGenerator.distance(samples[i - 1].p, samples[i].p);
        }
        if (d < 1) {
            return 1;
        }
        const pace = (samples[samples.length - 1].time - samples[from].time) / d;
        return pace > rules.spmax ? 1 : pace < rules.spmin ? 2 : 0;
    }
    private static point(p: Sample): TrackPoint {
        const value: TrackPoint = {
            latLng: { latitude: p.p.lat, longitude: p.p.lon },
            location: `${p.p.lon.toFixed(7).replace(/\.?0+$/, '')},${p.p.lat.toFixed(7).replace(/\.?0+$/, '')}`,
            locatetime: p.time, step: p.step
        };
        return value;
    }
    private static track(samples: Sample[], state: number, stop: boolean = false): Track {
        let d = 0.01;
        const points: TrackPoint[] = [];
        for (let i = 0; i < samples.length; i++) {
            points.push(DataGenerator.point(samples[i]));
            if (i > 0) {
                d += DataGenerator.distance(samples[i - 1].p, samples[i].p);
            }
        }
        const value: Track = {
            counts: samples.length, distance: d, duration: Math.floor((samples[samples.length - 1].time - samples[0].time) / 1000),
            points: points, status: stop ? 'stop' : state === 0 ? 'normal' : 'invalid', trid: uuidV4(), tstate: state
        };
        return value;
    }
    // intervalSeconds is retained for call compatibility; v2 has a 1 Hz hidden grid.
    static async generate(coordinates: GpsPoint[], userId: string, targetDistanceM: number, startTimeMs: number, intervalSeconds: number = 3, rules: PointRules = new PointRules(9, 180, 540), truncateToTarget: boolean = true, log: (level: LogLevel, msg: string) => void, seed: number = Math.floor(Math.random() * 2147483646) + 1, paceMinSec?: number, paceMaxSec?: number): Promise<RunOutcome> {
        if (coordinates.length < 2 || coordinates.length > 30000 || coordinates.some((p: GpsPoint): boolean => !Number.isFinite(p.lon) || !Number.isFinite(p.lat) || Math.abs(p.lon) > 180 || Math.abs(p.lat) > 85)
            || !Number.isFinite(targetDistanceM) || targetDistanceM < 100 || targetDistanceM > 50000
            || !Number.isSafeInteger(startTimeMs) || startTimeMs < 0 || startTimeMs > 8000000000000
            || !Number.isFinite(rules.spmin) || !Number.isFinite(rules.spmax) || rules.spmin <= 0 || rules.spmax < rules.spmin
            || !Number.isSafeInteger(seed)) {
            throw new Error('路线、距离、时间或配速规则无效');
        }
        const hasCustomPace = paceMinSec !== undefined && paceMaxSec !== undefined;
        if (hasCustomPace) {
            if (!Number.isFinite(paceMinSec) || !Number.isFinite(paceMaxSec) || paceMinSec! < 180 || paceMaxSec! > 540 || paceMinSec! > paceMaxSec!) {
                throw new Error('动态配速区间应在 3\'00"–9\'00"/km 之间');
            }
        }
        const target = truncateToTarget ? targetDistanceM : Math.max(targetDistanceM, DataGenerator.correctedRouteDistance(coordinates));
        if (target > 50000) {
            throw new Error('完整路线超过模拟距离上限');
        }
        const low = Math.max(1000 / rules.spmax + 0.15, 0.5);
        const high = Math.min(1000 / rules.spmin - 0.15, 5.2);
        if (low >= high) {
            throw new Error('配速规则没有可用的模拟速度区间');
        }
        const corrected = DataGenerator.correct(coordinates);
        const origin = corrected[0];
        const scaleY = 6371000 * Math.PI / 180;
        const scaleX = scaleY * Math.cos(origin.lat * Math.PI / 180);
        const raw: XY[] = [];
        for (let i = 0; i < corrected.length; i++) {
            const p = new XY((corrected[i].lon - origin.lon) * scaleX, (corrected[i].lat - origin.lat) * scaleY);
            if (raw.length === 0 || raw[raw.length - 1].distance(p) >= 0.01) {
                raw.push(p);
            }
        }
        if (raw.length < 2) {
            throw new Error('路线至少需要两个不同的点');
        }
        const closed = raw[0].distance(raw[raw.length - 1]) <= 15;
        if (!closed) {
            const back = raw.slice().reverse().slice(1);
            for (let i = 0; i < back.length; i++) {
                raw.push(back[i]);
            }
        }
        const rng = new Noise(seed);
        const path = new MotionPath(raw, rng.range(3, 8));
        const offset = closed ? rng.range(0, path.length) : rng.range(0, Math.min(25, path.length / 4));
        const dir = closed && rng.unit() < 0.5 ? -1 : 1;
        const rawSafeLow = Math.max(1000 / rules.spmax + 0.18, 0.5);
        const rawSafeHigh = Math.min(1000 / rules.spmin - 0.18, 5.2);
        const safeLow = rawSafeLow < rawSafeHigh ? rawSafeLow : low;
        const safeHigh = rawSafeLow < rawSafeHigh ? rawSafeHigh : high;
        let base: number;
        let drift: number;
        let customEndV: number = -1;
        if (hasCustomPace) {
            const vSlow = DataGenerator.clamp(1000 / paceMaxSec!, safeLow, safeHigh);
            const vFast = DataGenerator.clamp(1000 / paceMinSec!, safeLow, safeHigh);
            const vLo = Math.min(vSlow, vFast);
            const vHi = Math.max(vSlow, vFast);
            const span = vHi - vLo;
            const vStart = vLo + span * rng.range(0.55, 0.88);
            const fatigueDrop = rng.range(0.035, 0.085);
            const vFloor = Math.min(vStart, Math.max(vLo + 0.08 * span, safeLow + 0.06));
            base = vStart;
            drift = 0;
            customEndV = Math.max(vStart * (1 - fatigueDrop), vFloor);
        } else {
            base = DataGenerator.clamp(rng.range(2.75, 3.55), low, high);
            drift = rng.range(-0.04, 0.03);
        }
        const stopGoal = target + rng.range(15, 60);
        const wait = rng.unit() < 0.3 ? Math.floor(rng.range(3, 11)) : 0;
        const warm = Math.floor(rng.range(3, 8));
        const cool = Math.floor(rng.range(4, 9));
        const coolTarget = rng.range(0.4, 0.85);
        const lane = rng.range(-1.8, 1.8);
        const wave = rng.range(200, 400);
        const amplitude = rng.range(0.4, 0.8);
        const alpha = rng.range(0.06, 0.10);
        const sigma = customEndV >= 0 ? rng.range(0.14, 0.20) * DataGenerator.clamp(base / 3.1, 0.75, 1.12) : rng.range(0.14, 0.20);
        const cadence = Math.min(rng.range(2.68, 2.95), base / 1.03 - 0.24 * (base - 3.0));
        const lateralSigma = rng.range(0.8, 1.4);
        const forwardSigma = rng.range(0.35, 0.7);
        const skip = rng.range(0.22, 0.33);
        const phase = Math.floor(rng.range(0, 1000));
        const firstDelay = rng.unit() < 0.3 ? Math.floor(rng.range(150, 320) + 0.5) : 0;
        const turnCoeff = rng.range(0.12, 0.22);
        const slow = rng.unit() < 0.2;
        const slowAt = rng.range(0.4, 0.6) * stopGoal;
        const slowFor = Math.floor(rng.range(6, 13));
        const slowSpeed = customEndV >= 0 ? Math.min(Math.max(rng.range(1.4, 1.9), safeLow + 0.04), base * 0.88) : rng.range(1.4, 1.9);
        let slowStarted = -1;
        let cooling = -1;
        let coolStartV = 0;
        let s = 0;
        let v = wait > 0 ? 0 : 0.5;
        let steps = 0;
        let reported = 0;
        let cadenceNoise = 0;
        let lateral = 0;
        let forward = 0;
        const history: XY[] = [];
        const samples: Sample[] = [];
        let valid = 0;
        let next = 0;
        let lastGap = 1;
        for (let n = 0; n < 50000; n++) {
            const time = n;
            if (slow && slowStarted < 0 && s >= slowAt) {
                slowStarted = time;
            }
            if (n > 0) {
                if (time <= wait) {
                    v = 0;
                }
                else {
                    const runTime = time - wait;
                    if (wait > 0 && runTime === 1) {
                        v = 0.5;
                    }
                    const progress = Math.min(runTime / warm, 1);
                    const ramp = progress * progress * (3 - 2 * progress);
                    const frac = DataGenerator.clamp(s / stopGoal, 0, 1);
                    const cruise = customEndV >= 0 ? base - (base - customEndV) * Math.pow(frac, 1.35) : base * (1 + drift * frac);
                    let envelope = 0.5 + (cruise - 0.5) * ramp;
                    if (slowStarted >= 0 && time - slowStarted < slowFor) {
                        const elapsed = time - slowStarted;
                        const fade = Math.min(Math.min(elapsed / 2, (slowFor - elapsed) / 2), 1);
                        envelope += (slowSpeed - envelope) * fade;
                    }
                    let stepAlpha = alpha;
                    if (cooling >= 0) {
                        const f = Math.min((time - cooling) / cool, 1);
                        const smoothF = f * f * (3 - 2 * f);
                        envelope = coolStartV + (coolTarget - coolStartV) * smoothF;
                        stepAlpha = 0.35;
                    }
                    const pos = offset + dir * s;
                    const a = path.tangent(pos, dir);
                    const b = path.tangent(pos + dir * 5, dir);
                    const angle = Math.acos(DataGenerator.clamp(a.x * b.x + a.y * b.y, -1, 1));
                    const desired = envelope * (1 - turnCoeff * Math.min(angle / (Math.PI / 2), 1));
                    const old = v;
                    const vLoClamp = (customEndV >= 0 && progress >= 1 && cooling < 0) ? Math.max(safeLow * 0.90, 0.1) : 0.1;
                    const vHiClamp = (customEndV >= 0 && progress >= 1 && cooling < 0) ? Math.min(safeHigh * 1.03, 5.2) : 5.2;
                    v = DataGenerator.clamp(v + stepAlpha * (desired - v) + sigma * rng.normal(), vLoClamp, vHiClamp);
                    s += (old + v) / 2;
                    cadenceNoise = 0.85 * cadenceNoise + 0.06 * rng.normal();
                    const freq = v >= 1.8 ? DataGenerator.clamp(cadence + 0.24 * (v - 3) + cadenceNoise, 2.3, 3.3) : v >= 0.4 ? 1.4 + 0.45 * v : 0;
                    steps += freq;
                    if (rng.unit() >= 0.08) {
                        reported = Math.floor(steps);
                    }
                }
            }
            lateral = 0.92 * lateral + lateralSigma * Math.sqrt(1 - 0.92 * 0.92) * rng.normal();
            forward = 0.95 * forward + forwardSigma * Math.sqrt(1 - 0.95 * 0.95) * rng.normal();
            const pos = offset + dir * s;
            const center = path.at(pos);
            const tangent = path.tangent(pos, dir);
            const wrappedPos = ((pos % path.length) + path.length) % path.length;
            const basisSign = (!closed && wrappedPos >= path.length * 0.5) ? -1 : 1;
            const bx = tangent.x * basisSign;
            const by = tangent.y * basisSign;
            const side = lane + amplitude * Math.sin(2 * Math.PI * s / wave) + lateral;
            const x = center.x - side * by + forward * bx;
            const y = center.y + side * bx + forward * by;
            const observation = new XY(x + 0.08 * rng.normal(), y + 0.08 * rng.normal());
            if (history.length === 0) {
                history.push(observation);
                history.push(observation);
            }
            const filtered = new XY(0.15 * history[0].x + 0.70 * history[1].x + 0.15 * observation.x, 0.15 * history[0].y + 0.70 * history[1].y + 0.15 * observation.y);
            history[0] = history[1];
            history[1] = observation;
            if (n === next) {
                let jitter = 0;
                if (n === 0) {
                    jitter = firstDelay;
                }
                else {
                    const scale = rng.unit() < 0.95 ? 7 : 24;
                    jitter = Math.floor(DataGenerator.clamp(scale * rng.normal(), -55, 55) + 0.5);
                }
                const p = new GpsPoint(Math.floor((origin.lon + filtered.x / scaleX) * 1e7 + 0.5) / 1e7, Math.floor((origin.lat + filtered.y / scaleY) * 1e7 + 0.5) / 1e7);
                samples.push(new Sample(p, startTimeMs + phase + n * 1000 + jitter, reported));
                const state = DataGenerator.classify(samples, rules);
                const i = samples.length - 1;
                samples[i].state = state;
                if (i >= 2 && state === 0) {
                    valid += DataGenerator.distance(samples[i - 1].p, p);
                }
                if (cooling < 0 && valid >= stopGoal) {
                    cooling = time;
                    coolStartV = v;
                }
                if (cooling >= 0 && time - cooling >= cool && v <= 0.9) {
                    break;
                }
                lastGap = (n === 0 && firstDelay > 0) ? 1 : rng.unit() < (lastGap === 2 ? 0.85 * skip : skip) ? 2 : 1;
                next = n + lastGap;
            }
            if (n === 49999) {
                throw new Error('模拟达到时间上限，无法满足有效距离');
            }
        }
        if (samples.length >= 3 && samples[2].state !== 0) {
            const initState = samples[2].state;
            samples[0].state = initState;
            samples[1].state = initState;
        }
        const tracks: Track[] = [];
        let from = 0;
        let state = samples[1].state;
        for (let i = 2; i < samples.length; i++) {
            if (samples[i].state !== state) {
                tracks.push(DataGenerator.track(samples.slice(from, i), state));
                from = i - 1;
                state = samples[i].state;
            }
        }
        tracks.push(DataGenerator.track(samples.slice(from), state));
        let totalD = 0;
        let totalT = 0;
        for (let i = 0; i < tracks.length; i++) {
            totalD += tracks[i].distance;
            totalT += tracks[i].duration;
        }
        const pace = Math.floor(totalT / ((totalD + 0.01) / 1000));
        tracks.push(DataGenerator.track(samples.slice(-1), 0, true));
        const coords: GpsPoint[] = [];
        const output: TrackSample[] = [];
        let maxGap = 0;
        let jumpCount = 0;
        for (let i = 0; i < samples.length; i++) {
            coords.push(samples[i].p);
            output.push(new TrackSample(samples[i].p.lon, samples[i].p.lat, samples[i].time));
            if (i > 0) {
                const d = DataGenerator.distance(samples[i - 1].p, samples[i].p);
                maxGap = Math.max(maxGap, d);
                if (d > DataGenerator.JUMP_THRESHOLD_M) {
                    jumpCount++;
                }
            }
        }
        const actual = DataGenerator.routeDistance(coords);
        const duration = Math.floor((samples[samples.length - 1].time - samples[0].time) / 1000);
        const payload: PayloadItem = { fravg: 0, id: rules.id, sid: uuidV4(), signpoints: [], spavg: pace, state: '0', tracks: tracks, userId: userId };
        log(LogLevel.INFO, `运动仿真 v2：${samples.length} 点，${tracks.length} 段，有效距离 ${valid.toFixed(2)}m`);
        return new RunOutcome([payload], actual, duration, samples.length, tracks.length, maxGap, jumpCount, DataGenerator.distance(coords[0], coords[coords.length - 1]), output, duration / (actual / 1000) / 60);
    }

    /** 本地离线几何智能拟合：识别操场椭圆跑道或道路转弯圆角化并均匀补点，输入输出保持 BD09。 */
    static smartFit(points: GpsPoint[], spacingM: number = 6.0): GpsPoint[] {
        if (points.length < 2) {
            return points.slice();
        }
        const spacing = DataGenerator.clamp(spacingM, 2.0, 20.0);
        const origin = points[0];
        const sy = 6371000 * Math.PI / 180;
        const sx = sy * Math.max(Math.cos(origin.lat * Math.PI / 180), 1e-6);
        const xy: XY[] = [];
        for (let i = 0; i < points.length; i++) {
            xy.push(new XY((points[i].lon - origin.lon) * sx, (points[i].lat - origin.lat) * sy));
        }
        const stadium = DataGenerator.tryFitStadiumXy(xy, spacing);
        const fitted = stadium !== null ? stadium : DataGenerator.fitRoadCornersXy(xy, spacing);
        const out: GpsPoint[] = [];
        for (let i = 0; i < fitted.length; i++) {
            out.push(new GpsPoint(origin.lon + fitted[i].x / sx, origin.lat + fitted[i].y / sy));
        }
        return out;
    }

    private static resampleXy(pts: XY[], spacing: number): XY[] {
        if (pts.length < 2) {
            return pts.slice();
        }
        const out: XY[] = [pts[0]];
        let acc = 0;
        for (let i = 0; i < pts.length - 1; i++) {
            let curA = pts[i];
            const b = pts[i + 1];
            const d = curA.distance(b);
            if (d < 1e-6) {
                continue;
            }
            let rem = d;
            while (acc + rem >= spacing) {
                const need = spacing - acc;
                const f = need / rem;
                const next = curA.mix(b, f);
                out.push(next);
                curA = next;
                rem -= need;
                acc = 0;
            }
            acc += rem;
        }
        const tail = pts[pts.length - 1];
        if (tail.distance(out[out.length - 1]) > 0.5) {
            out.push(tail);
        }
        return out;
    }

    private static tryFitStadiumXy(xy: XY[], spacing: number): XY[] | null {
        if (xy.length < 6) {
            return null;
        }
        const raw = xy.slice();
        const closeDist = raw[0].distance(raw[raw.length - 1]);
        if (closeDist > 35) {
            return null;
        }
        if (closeDist < 2 && raw.length > 3) {
            raw.pop();
        }
        const n = raw.length;
        let perim = 0;
        let area2 = 0;
        for (let i = 0; i < n; i++) {
            const a = raw[i];
            const b = raw[(i + 1) % n];
            perim += a.distance(b);
            area2 += a.x * b.y - b.x * a.y;
        }
        if (perim < 240 || perim > 620) {
            return null;
        }
        const ccw = area2 >= 0;
        const loopPts = raw.slice();
        loopPts.push(raw[0]);
        const uniform = DataGenerator.resampleXy(loopPts, 4.0);
        if (uniform.length > 2) {
            uniform.pop();
        }
        let mx = 0;
        let my = 0;
        for (let i = 0; i < uniform.length; i++) {
            mx += uniform[i].x;
            my += uniform[i].y;
        }
        mx /= uniform.length;
        my /= uniform.length;
        let cxx = 0;
        let cxy = 0;
        let cyy = 0;
        for (let i = 0; i < uniform.length; i++) {
            const dx = uniform[i].x - mx;
            const dy = uniform[i].y - my;
            cxx += dx * dx;
            cxy += dx * dy;
            cyy += dy * dy;
        }
        const theta = 0.5 * Math.atan2(2 * cxy, cxx - cyy);
        const ux = Math.cos(theta);
        const uy = Math.sin(theta);
        const vx = -uy;
        const vy = ux;
        let uMin = Number.POSITIVE_INFINITY;
        let uMax = Number.NEGATIVE_INFINITY;
        let vMin = Number.POSITIVE_INFINITY;
        let vMax = Number.NEGATIVE_INFINITY;
        const uv: XY[] = [];
        for (let i = 0; i < raw.length; i++) {
            const dx = raw[i].x - mx;
            const dy = raw[i].y - my;
            const pu = dx * ux + dy * uy;
            const pv = dx * vx + dy * vy;
            if (pu < uMin) { uMin = pu; }
            if (pu > uMax) { uMax = pu; }
            if (pv < vMin) { vMin = pv; }
            if (pv > vMax) { vMax = pv; }
            uv.push(new XY(pu, pv));
        }
        const uCenter = (uMin + uMax) * 0.5;
        const vCenter = (vMin + vMax) * 0.5;
        let r = (vMax - vMin) * 0.5;
        const h = Math.max(0, (uMax - uMin) - (vMax - vMin)) * 0.5;
        if (r < 22 || r > 62 || h < 12 || h > 85) {
            return null;
        }
        const signedDist = (p: XY, radius: number): number => {
            const lu = p.x - uCenter;
            const lv = p.y - vCenter;
            return Math.abs(lu) <= h ? Math.abs(lv) - radius : Math.hypot(Math.abs(lu) - h, lv) - radius;
        };
        let errSum = 0;
        for (let i = 0; i < uv.length; i++) {
            errSum += signedDist(uv[i], r);
        }
        r = Math.max(15, r + errSum / uv.length);
        let sqSum = 0;
        for (let i = 0; i < uv.length; i++) {
            const e = signedDist(uv[i], r);
            sqSum += e * e;
        }
        const rmse = Math.sqrt(sqSum / uv.length);
        const stadiumPerim = 4 * h + 2 * Math.PI * r;
        if (rmse > 11.5 || Math.abs(stadiumPerim - perim) / stadiumPerim > 0.22) {
            return null;
        }
        const cx = mx + uCenter * ux + vCenter * vx;
        const cy = my + uCenter * uy + vCenter * vy;
        const localToWorld = (lu: number, lv: number): XY => new XY(cx + lu * ux + lv * vx, cy + lu * uy + lv * vy);
        const arcLen = Math.PI * r;
        const seg1 = 2 * h;
        const seg2 = 2 * h + arcLen;
        const seg3 = 4 * h + arcLen;
        const stadiumAt = (s: number): XY => {
            const w = ((s % stadiumPerim) + stadiumPerim) % stadiumPerim;
            if (w < seg1) {
                return localToWorld(-h + w, -r);
            }
            if (w < seg2) {
                const a = -Math.PI * 0.5 + (w - seg1) / r;
                return localToWorld(h + r * Math.cos(a), r * Math.sin(a));
            }
            if (w < seg3) {
                return localToWorld(h - (w - seg2), r);
            }
            const a = Math.PI * 0.5 + (w - seg3) / r;
            return localToWorld(-h + r * Math.cos(a), r * Math.sin(a));
        };
        const count = Math.max(24, Math.round(stadiumPerim / spacing));
        let bestS = 0;
        let bestD = Number.POSITIVE_INFINITY;
        for (let m = 0; m < count * 2; m++) {
            const cand = stadiumPerim * m / (count * 2);
            const d = stadiumAt(cand).distance(raw[0]);
            if (d < bestD) {
                bestD = d;
                bestS = cand;
            }
        }
        const fitted: XY[] = [];
        for (let j = 0; j <= count; j++) {
            const delta = stadiumPerim * j / count;
            fitted.push(stadiumAt(ccw ? bestS + delta : bestS - delta));
        }
        return fitted;
    }

    private static fitRoadCornersXy(xy: XY[], spacing: number): XY[] {
        const closed = xy.length >= 3 && xy[0].distance(xy[xy.length - 1]) <= 25;
        const raw = xy.slice();
        if (closed && raw[0].distance(raw[raw.length - 1]) < 1) {
            raw.pop();
        }
        const n = raw.length;
        const dense: XY[] = [];
        for (let i = 0; i < n; i++) {
            if (!closed && (i === 0 || i === n - 1)) {
                dense.push(raw[i]);
                continue;
            }
            const a = raw[(i + n - 1) % n];
            const b = raw[i];
            const c = raw[(i + 1) % n];
            const ab = a.distance(b);
            const bc = b.distance(c);
            if (ab < 0.5 || bc < 0.5) {
                dense.push(b);
                continue;
            }
            const dot = DataGenerator.clamp(((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (ab * bc), -1, 1);
            const turnAngle = Math.acos(dot);
            if (turnAngle > 10 * Math.PI / 180 && turnAngle < 155 * Math.PI / 180) {
                const targetR = turnAngle <= 45 * Math.PI / 180 ? 12 : 8;
                const trim = Math.min(targetR, ab * 0.45, bc * 0.45);
                const pre = b.mix(a, trim / ab);
                const post = b.mix(c, trim / bc);
                for (let k = 0; k <= 10; k++) {
                    const f = k / 10;
                    const u = 1 - f;
                    dense.push(new XY(u * u * pre.x + 2 * u * f * b.x + f * f * post.x,
                        u * u * pre.y + 2 * u * f * b.y + f * f * post.y));
                }
            } else {
                dense.push(b);
            }
        }
        if (closed && dense.length > 0) {
            dense.push(dense[0]);
        }
        return DataGenerator.resampleXy(dense, spacing);
    }
}
