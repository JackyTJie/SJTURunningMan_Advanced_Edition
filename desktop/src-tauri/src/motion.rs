//! Research simulation v2. Parameters describe a model, not a recovered GNSS mechanism.
use crate::route::{self, Point};
use serde_json::{json, Value};
use std::f64::consts::PI;
use uuid::Uuid;

pub(crate) struct Simulation {
    pub points: Vec<Point>,
    pub tracks: Vec<Value>,
    pub distance: f64,
    pub duration: i64,
    pub pace: i64,
}

// Park–Miller + Box–Muller; the same stream is implemented independently on all platforms.
struct Random {
    state: i64,
}
impl Random {
    fn new(seed: i64) -> Self {
        Self {
            state: seed.rem_euclid(2_147_483_646) + 1,
        }
    }
    fn unit(&mut self) -> f64 {
        self.state = self.state * 48_271 % 2_147_483_647;
        self.state as f64 / 2_147_483_647.0
    }
    fn range(&mut self, lo: f64, hi: f64) -> f64 {
        lo + (hi - lo) * self.unit()
    }
    fn normal(&mut self) -> f64 {
        (-2.0 * self.unit().ln()).sqrt() * (2.0 * PI * self.unit()).cos()
    }
}
#[derive(Clone, Copy)]
struct XY {
    x: f64,
    y: f64,
}
impl XY {
    fn mix(self, b: Self, f: f64) -> Self {
        Self {
            x: self.x + (b.x - self.x) * f,
            y: self.y + (b.y - self.y) * f,
        }
    }
    fn distance(self, b: Self) -> f64 {
        (b.x - self.x).hypot(b.y - self.y)
    }
}
struct Path {
    vertices: Vec<XY>,
    cumulative: Vec<f64>,
    length: f64,
}
impl Path {
    fn new(mut raw: Vec<XY>, radius: f64) -> Result<Self, String> {
        if raw.first().unwrap().distance(*raw.last().unwrap()) < 0.01 {
            raw.pop();
        }
        let mut vertices = Vec::new();
        for i in 0..raw.len() {
            let a = raw[(i + raw.len() - 1) % raw.len()];
            let b = raw[i];
            let c = raw[(i + 1) % raw.len()];
            let ab = a.distance(b);
            let bc = b.distance(c);
            let dot = ((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (ab * bc);
            // A reversal remains on the chosen route and is handled by turn deceleration.
            if dot < (PI / 12.0).cos() && dot > -0.98 {
                let trim = radius.min(ab * 0.45).min(bc * 0.45);
                let pre = b.mix(a, trim / ab);
                let post = b.mix(c, trim / bc);
                for k in 0..=8 {
                    let f = k as f64 / 8.0;
                    vertices.push(pre.mix(b, f).mix(b.mix(post, f), f));
                }
            } else {
                vertices.push(b);
            }
        }
        vertices.push(vertices[0]);
        let mut clean = vec![vertices[0]];
        for p in vertices.into_iter().skip(1) {
            if clean.last().unwrap().distance(p) > 0.001 {
                clean.push(p);
            }
        }
        let mut cumulative = vec![0.0];
        for pair in clean.windows(2) {
            cumulative.push(cumulative.last().unwrap() + pair[0].distance(pair[1]));
        }
        let length = *cumulative.last().unwrap();
        if length < 1.0 {
            return Err("路线长度不足 1 m".into());
        }
        Ok(Self {
            vertices: clean,
            cumulative,
            length,
        })
    }
    fn at(&self, s: f64) -> XY {
        let s = s.rem_euclid(self.length);
        let i = self
            .cumulative
            .partition_point(|v| *v <= s)
            .saturating_sub(1)
            .min(self.vertices.len() - 2);
        self.vertices[i].mix(
            self.vertices[i + 1],
            (s - self.cumulative[i]) / (self.cumulative[i + 1] - self.cumulative[i]),
        )
    }
    fn tangent(&self, s: f64, dir: f64) -> XY {
        let a = self.at(s - dir * 0.5);
        let b = self.at(s + dir * 0.5);
        let d = a.distance(b);
        if d >= 0.2 {
            return XY {
                x: (b.x - a.x) / d,
                y: (b.y - a.y) / d,
            };
        }
        let wrapped = s.rem_euclid(self.length);
        let i = self
            .cumulative
            .partition_point(|v| *v <= wrapped)
            .saturating_sub(1)
            .min(self.vertices.len() - 2);
        let p0 = self.vertices[i];
        let p1 = self.vertices[i + 1];
        let seg_d = p0.distance(p1).max(1e-9);
        XY {
            x: dir * (p1.x - p0.x) / seg_d,
            y: dir * (p1.y - p0.y) / seg_d,
        }
    }
}
#[derive(Clone)]
struct Sample {
    p: Point,
    time: i64,
    step: i64,
    state: i32,
}
fn point_json(p: &Sample) -> Value {
    fn fmt(v: f64) -> String {
        format!("{v:.7}")
            .trim_end_matches('0')
            .trim_end_matches('.')
            .to_owned()
    }
    json!({"latLng":{"latitude":p.p.lat,"longitude":p.p.lon},
        "location":format!("{},{}",fmt(p.p.lon),fmt(p.p.lat)),"locatetime":p.time,"step":p.step})
}
fn classify(samples: &[Sample], min: f64, max: f64) -> i32 {
    if samples.len() < 3 {
        return 0;
    }
    let win = &samples[samples.len().saturating_sub(20)..];
    let d: f64 = win
        .windows(2)
        .map(|p| route::haversine(p[0].p, p[1].p))
        .sum();
    if d < 1.0 {
        return 1;
    }
    let pace = (win.last().unwrap().time - win[0].time) as f64 / d;
    if pace > max {
        1
    } else if pace < min {
        2
    } else {
        0
    }
}
fn track(samples: &[Sample], state: i32, stop: bool) -> Value {
    let distance = 0.01
        + samples
            .windows(2)
            .map(|p| route::haversine(p[0].p, p[1].p))
            .sum::<f64>();
    json!({"counts":samples.len(),"distance":distance,
        "duration":(samples.last().unwrap().time-samples[0].time)/1000,
        "points":samples.iter().map(point_json).collect::<Vec<_>>(),
        "status":if stop {"stop"} else if state==0 {"normal"} else {"invalid"},
        "trid":Uuid::new_v4().to_string(),"tstate":state})
}

#[cfg(test)]
pub(crate) fn generate(
    input: &[Point],
    target: f64,
    start: i64,
    min: f64,
    max: f64,
    seed: i64,
) -> Result<Simulation, String> {
    generate_with_pace(input, target, start, min, max, None, seed)
}

pub(crate) fn generate_with_pace(
    input: &[Point],
    target: f64,
    start: i64,
    min: f64,
    max: f64,
    pace_range: Option<(f64, f64)>,
    seed: i64,
) -> Result<Simulation, String> {
    if input.len() < 2
        || input.len() > 30_000
        || input.iter().any(|p| {
            !p.lon.is_finite() || !p.lat.is_finite() || p.lon.abs() > 180.0 || p.lat.abs() > 85.0
        })
        || !target.is_finite()
        || !(100.0..=50_000.0).contains(&target)
        || !min.is_finite()
        || !max.is_finite()
        || min <= 0.0
        || max < min
        || !(0..=8_000_000_000_000).contains(&start)
    {
        return Err("路线、距离、时间或配速规则无效".into());
    }
    if let Some((p_min, p_max)) = pace_range {
        if !p_min.is_finite()
            || !p_max.is_finite()
            || p_min < 180.0
            || p_max > 540.0
            || p_min > p_max
        {
            return Err("动态配速区间应在 3'00\"–9'00\"/km 之间".into());
        }
    }
    let low = (1000.0 / max + 0.15).max(0.5);
    let high = (1000.0 / min - 0.15).min(5.2);
    if low >= high {
        return Err("配速规则没有可用的模拟速度区间".into());
    }
    let corrected = route::corrected(input);
    let origin = corrected[0];
    let scale_y = 6_371_000.0 * PI / 180.0;
    let scale_x = scale_y * origin.lat.to_radians().cos();
    let mut raw: Vec<XY> = Vec::new();
    for p in corrected {
        let p = XY {
            x: (p.lon - origin.lon) * scale_x,
            y: (p.lat - origin.lat) * scale_y,
        };
        if raw.last().is_none_or(|last| last.distance(p) >= 0.01) {
            raw.push(p);
        }
    }
    if raw.len() < 2 {
        return Err("路线至少需要两个不同的点".into());
    }
    let closed = raw[0].distance(*raw.last().unwrap()) <= 15.0;
    if !closed {
        let back: Vec<_> = raw.iter().rev().skip(1).copied().collect();
        raw.extend(back);
    }
    let mut rng = Random::new(seed);
    let path = Path::new(raw, rng.range(3.0, 8.0))?;
    let offset = if closed {
        rng.range(0.0, path.length)
    } else {
        rng.range(0.0, 25.0_f64.min(path.length / 4.0))
    };
    let dir = if closed && rng.unit() < 0.5 {
        -1.0
    } else {
        1.0
    };
    // 未传自定义区间时保持 v2 原始随机序列以通过跨平台一致性夹具；
    // 传入用户动态配速区间时采用体育学渐进疲劳曲线（前稳后缓降，且锁在有效区间内）。
    let (base, drift, custom_end_v, rule_floor) = if let Some((p_min, p_max)) = pace_range {
        let raw_safe_low = (1000.0 / max + 0.18).max(0.5);
        let raw_safe_high = (1000.0 / min - 0.18).min(5.2);
        let (safe_low, safe_high) = if raw_safe_low < raw_safe_high {
            (raw_safe_low, raw_safe_high)
        } else {
            (low, high)
        };
        let v_slow = (1000.0 / p_max).clamp(safe_low, safe_high);
        let v_fast = (1000.0 / p_min).clamp(safe_low, safe_high);
        let (v_lo, v_hi) = if v_slow <= v_fast {
            (v_slow, v_fast)
        } else {
            (v_fast, v_slow)
        };
        let span = v_hi - v_lo;
        let v_start = v_lo + span * rng.range(0.55, 0.88);
        let fatigue_drop = rng.range(0.035, 0.085);
        let v_floor = (v_lo + 0.08 * span).max(safe_low + 0.06).min(v_start);
        let v_end = (v_start * (1.0 - fatigue_drop)).max(v_floor);
        (v_start, 0.0, Some(v_end), Some((safe_low, safe_high)))
    } else {
        (
            rng.range(2.75, 3.55).clamp(low, high),
            rng.range(-0.04, 0.03),
            None,
            None,
        )
    };
    let stop_goal = target + rng.range(15.0, 60.0);
    let wait = if rng.unit() < 0.3 {
        rng.range(3.0, 11.0).floor()
    } else {
        0.0
    };
    let warm = rng.range(3.0, 8.0).floor();
    let cool = rng.range(4.0, 9.0).floor();
    let cool_target = rng.range(0.4, 0.85);
    let lane = rng.range(-1.8, 1.8);
    let wave = rng.range(200.0, 400.0);
    let amplitude = rng.range(0.4, 0.8);
    let alpha = rng.range(0.06, 0.10);
    let sigma = if custom_end_v.is_some() {
        rng.range(0.14, 0.20) * (base / 3.1).clamp(0.75, 1.12)
    } else {
        rng.range(0.14, 0.20)
    };
    let cadence = rng.range(2.68, 2.95).min(base / 1.03 - 0.24 * (base - 3.0));
    let lateral_sigma = rng.range(0.8, 1.4);
    let forward_sigma = rng.range(0.35, 0.7);
    let skip = rng.range(0.22, 0.33);
    let phase = rng.range(0.0, 1000.0).floor() as i64;
    let first_delay = if rng.unit() < 0.3 {
        (rng.range(150.0, 320.0) + 0.5).floor() as i64
    } else {
        0
    };
    let turn_coeff = rng.range(0.12, 0.22);
    let slow = rng.unit() < 0.2;
    let slow_at = rng.range(0.4, 0.6) * stop_goal;
    let slow_for = rng.range(6.0, 13.0).floor();
    let slow_speed = {
        let raw_slow = rng.range(1.4, 1.9);
        if let Some((safe_low, _)) = rule_floor {
            raw_slow.max(safe_low + 0.04).min(base * 0.88)
        } else {
            raw_slow
        }
    };
    let mut slow_started: Option<f64> = None;
    let mut cooling: Option<(f64, f64)> = None;
    let mut s = 0.0;
    let mut v = if wait > 0.0 { 0.0 } else { 0.5 };
    let mut steps = 0.0;
    let mut reported = 0;
    let mut cadence_noise = 0.0;
    let mut lateral = 0.0;
    let mut forward = 0.0;
    let mut observation_history: Vec<XY> = Vec::new();
    let mut samples: Vec<Sample> = Vec::new();
    let mut valid = 0.0;
    let mut next = 0;
    let mut last_gap = 1;
    for n in 0..50_000 {
        let time = n as f64;
        if slow && slow_started.is_none() && s >= slow_at {
            slow_started = Some(time);
        }
        if n > 0 {
            if time <= wait {
                v = 0.0;
            } else {
                let run_time = time - wait;
                if wait > 0.0 && run_time == 1.0 {
                    v = 0.5;
                }
                let progress = (run_time / warm).min(1.0);
                let ramp = progress * progress * (3.0 - 2.0 * progress);
                let frac = (s / stop_goal).clamp(0.0, 1.0);
                let cruise = if let Some(v_end) = custom_end_v {
                    // 体育学渐进疲劳曲线：前程平稳，后程受心率漂移与肌疲劳影响缓慢降速，不掉出有效区间
                    let fatigue_curve = frac.powf(1.35);
                    base - (base - v_end) * fatigue_curve
                } else {
                    base * (1.0 + drift * frac)
                };
                let mut envelope = 0.5 + (cruise - 0.5) * ramp;
                if let Some(t) = slow_started {
                    let elapsed = time - t;
                    if elapsed < slow_for {
                        let fade = (elapsed / 2.0).min((slow_for - elapsed) / 2.0).min(1.0);
                        envelope += (slow_speed - envelope) * fade;
                    }
                }
                let step_alpha = if let Some((t, start_v)) = cooling {
                    let f = ((time - t) / cool).min(1.0);
                    let smooth_f = f * f * (3.0 - 2.0 * f);
                    envelope = start_v + (cool_target - start_v) * smooth_f;
                    0.35
                } else {
                    alpha
                };
                let pos = offset + dir * s;
                let a = path.tangent(pos, dir);
                let b = path.tangent(pos + dir * 5.0, dir);
                let angle = (a.x * b.x + a.y * b.y).clamp(-1.0, 1.0).acos();
                let desired = envelope * (1.0 - turn_coeff * (angle / (PI / 2.0)).min(1.0));
                let old = v;
                let (v_min_clamp, v_max_clamp) = if progress >= 1.0 && cooling.is_none() {
                    if let Some((safe_low, safe_high)) = rule_floor {
                        ((safe_low * 0.90).max(0.1), (safe_high * 1.03).min(5.2))
                    } else {
                        (0.1, 5.2)
                    }
                } else {
                    (0.1, 5.2)
                };
                v = (v + step_alpha * (desired - v) + sigma * rng.normal())
                    .clamp(v_min_clamp, v_max_clamp);
                s += (old + v) / 2.0;
                cadence_noise = 0.85 * cadence_noise + 0.06 * rng.normal();
                let freq = if v >= 1.8 {
                    (cadence + 0.24 * (v - 3.0) + cadence_noise).clamp(2.3, 3.3)
                } else if v >= 0.4 {
                    1.4 + 0.45 * v
                } else {
                    0.0
                };
                steps += freq;
                if rng.unit() >= 0.08 {
                    reported = steps.floor() as i64;
                }
            }
        }
        lateral = 0.92 * lateral + lateral_sigma * (1.0_f64 - 0.92 * 0.92).sqrt() * rng.normal();
        forward = 0.95 * forward + forward_sigma * (1.0_f64 - 0.95 * 0.95).sqrt() * rng.normal();
        let pos = offset + dir * s;
        let center = path.at(pos);
        let tangent = path.tangent(pos, dir);
        let basis_sign = if !closed && pos.rem_euclid(path.length) >= path.length * 0.5 {
            -1.0
        } else {
            1.0
        };
        let bx = tangent.x * basis_sign;
        let by = tangent.y * basis_sign;
        let side = lane + amplitude * (2.0 * PI * s / wave).sin() + lateral;
        let x = center.x - side * by + forward * bx;
        let y = center.y + side * bx + forward * by;
        let raw_observation = XY {
            x: x + 0.08 * rng.normal(),
            y: y + 0.08 * rng.normal(),
        };
        if observation_history.is_empty() {
            observation_history.push(raw_observation);
            observation_history.push(raw_observation);
        }
        let filtered = XY {
            x: 0.15 * observation_history[0].x
                + 0.70 * observation_history[1].x
                + 0.15 * raw_observation.x,
            y: 0.15 * observation_history[0].y
                + 0.70 * observation_history[1].y
                + 0.15 * raw_observation.y,
        };
        observation_history[0] = observation_history[1];
        observation_history[1] = raw_observation;
        let x = filtered.x;
        let y = filtered.y;
        if n == next {
            let jitter = if n == 0 {
                first_delay
            } else {
                let scale = if rng.unit() < 0.95 { 7.0 } else { 24.0 };
                ((scale * rng.normal()).clamp(-55.0, 55.0) + 0.5).floor() as i64
            };
            let p = Point {
                lon: ((origin.lon + x / scale_x) * 1e7).round() / 1e7,
                lat: ((origin.lat + y / scale_y) * 1e7).round() / 1e7,
            };
            samples.push(Sample {
                p,
                time: start + phase + n * 1000 + jitter,
                step: reported,
                state: 0,
            });
            let state = classify(&samples, min, max);
            let i = samples.len() - 1;
            samples[i].state = state;
            if i >= 2 && state == 0 {
                valid += route::haversine(samples[i - 1].p, p);
            }
            if cooling.is_none() && valid >= stop_goal {
                cooling = Some((time, v));
            }
            if cooling.is_some_and(|(t, _)| time - t >= cool) && v <= 0.9 {
                break;
            }
            last_gap = if n == 0 && first_delay > 0 {
                1
            } else if rng.unit() < if last_gap == 2 { 0.85 * skip } else { skip } {
                2
            } else {
                1
            };
            next = n + last_gap;
        }
        if n == 49_999 {
            return Err("模拟达到时间上限，无法满足有效距离".into());
        }
    }
    if samples.len() >= 3 && samples[2].state != 0 {
        let init_state = samples[2].state;
        samples[0].state = init_state;
        samples[1].state = init_state;
    }
    let mut tracks = Vec::new();
    let mut from = 0;
    let mut state = samples[1].state;
    for i in 2..samples.len() {
        if samples[i].state != state {
            tracks.push(track(&samples[from..i], state, false));
            from = i - 1;
            state = samples[i].state;
        }
    }
    tracks.push(track(&samples[from..], state, false));
    let total_d: f64 = tracks.iter().map(|t| t["distance"].as_f64().unwrap()).sum();
    let total_t: i64 = tracks.iter().map(|t| t["duration"].as_i64().unwrap()).sum();
    let pace = (total_t as f64 / ((total_d + 0.01) / 1000.0)).floor() as i64;
    tracks.push(track(&samples[samples.len() - 1..], 0, true));
    let points: Vec<_> = samples.iter().map(|s| s.p).collect();
    let distance = route::distance(&points);
    let duration = (samples.last().unwrap().time - samples[0].time) / 1000;
    Ok(Simulation {
        points,
        tracks,
        distance,
        duration,
        pace,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    fn check(result: &Simulation, target: f64) {
        let tracks = &result.tracks;
        let mut valid = 0.0;
        let mut last: Option<Value> = None;
        let mut unique = Vec::new();
        let mut total_d = 0.0;
        let mut total_t = 0;
        for (i, t) in tracks.iter().enumerate() {
            let ps = t["points"].as_array().unwrap();
            assert_eq!(t["counts"], ps.len());
            assert!(t["tstate"].is_i64());
            assert!(t.get("stime").is_none());
            assert!(t.get("etime").is_none());
            if let Some(last) = &last {
                assert_eq!(&ps[0], last);
            }
            let coords: Vec<_> = ps
                .iter()
                .map(|p| Point {
                    lon: p["latLng"]["longitude"].as_f64().unwrap(),
                    lat: p["latLng"]["latitude"].as_f64().unwrap(),
                })
                .collect();
            let d = route::distance(&coords);
            assert!((t["distance"].as_f64().unwrap() - d - 0.01).abs() < 1e-7);
            let duration = (ps.last().unwrap()["locatetime"].as_i64().unwrap()
                - ps[0]["locatetime"].as_i64().unwrap())
                / 1000;
            assert_eq!(t["duration"], duration);
            if t["status"] == "normal" {
                valid += d;
                let dt_ms = ps.last().unwrap()["locatetime"].as_i64().unwrap()
                    - ps[0]["locatetime"].as_i64().unwrap();
                let seg_pace = dt_ms as f64 / d;
                assert!(
                    (180.0..=540.0).contains(&seg_pace),
                    "normal segment {i} pace {seg_pace:.1} out of [180, 540]"
                );
            }
            if i < tracks.len() - 1 {
                total_d += t["distance"].as_f64().unwrap();
                total_t += duration;
            }
            for p in ps {
                let loc = p["location"]
                    .as_str()
                    .unwrap()
                    .split(',')
                    .map(|v| v.parse::<f64>().unwrap())
                    .collect::<Vec<_>>();
                assert_eq!(loc[0], p["latLng"]["longitude"].as_f64().unwrap());
                assert_eq!(loc[1], p["latLng"]["latitude"].as_f64().unwrap());
                if unique.last() != Some(p) {
                    unique.push(p.clone());
                }
            }
            last = Some(ps.last().unwrap().clone());
        }
        assert!(valid >= target, "valid {valid}, target {target}");
        assert_eq!(tracks.last().unwrap()["status"], "stop");
        assert_eq!(tracks.last().unwrap()["counts"], 1);
        assert_eq!(unique.len(), result.points.len());
        assert_eq!(unique[0]["step"], 0);
        assert_eq!(
            result.pace,
            (total_t as f64 / ((total_d + 0.01) / 1000.0)).floor() as i64
        );
        let final_step = unique.last().unwrap()["step"].as_i64().unwrap() as f64;
        let stride = result.distance / final_step;
        assert!(
            (0.95..=1.30).contains(&stride),
            "stride {stride:.3} out of [0.95, 1.30]"
        );
        let (mut cos_sum, mut sin_sum) = (0.0, 0.0);
        for p in &unique {
            let angle =
                (p["locatetime"].as_i64().unwrap().rem_euclid(1000) as f64) * 2.0 * PI / 1000.0;
            cos_sum += angle.cos();
            sin_sum += angle.sin();
        }
        let r = (cos_sum / unique.len() as f64)
            .hypot(sin_sum / unique.len() as f64)
            .clamp(1e-300, 1.0);
        let phase_sd = (-2.0 * r.ln()).sqrt() * 1000.0 / (2.0 * PI);
        assert!(phase_sd < 20.0, "phase circular sd {phase_sd:.2}ms >= 20ms");
        let mut short = 0;
        let mut long = 0;
        for (idx, pair) in unique.windows(2).enumerate() {
            let dt =
                pair[1]["locatetime"].as_i64().unwrap() - pair[0]["locatetime"].as_i64().unwrap();
            if (idx == 0 && (450..=900).contains(&dt)) || (870..=1130).contains(&dt) {
                short += 1;
            } else {
                assert!((1870..=2130).contains(&dt), "unexpected dt {dt} at {idx}");
                long += 1;
            }
            assert!(pair[1]["step"].as_i64().unwrap() >= pair[0]["step"].as_i64().unwrap());
        }
        let ratio = long as f64 / (long + short) as f64;
        assert!((0.12..0.43).contains(&ratio));
    }
    #[test]
    fn fifty_seeded_runs_preserve_physical_and_protocol_invariants() {
        let route = route::parse(route::DEFAULT_ROUTE).unwrap();
        for seed in 0..50 {
            check(
                &generate(&route, 1200.0, 1_700_000_000_000, 180.0, 540.0, seed).unwrap(),
                1200.0,
            );
        }
    }
    #[test]
    fn open_route_repeats_without_teleporting_and_is_reproducible() {
        let route = [
            Point {
                lon: 121.43,
                lat: 31.03,
            },
            Point {
                lon: 121.435,
                lat: 31.03,
            },
        ];
        let a = generate(&route, 1200.0, 1_700_000_000_000, 180.0, 540.0, 42).unwrap();
        let b = generate(&route, 1200.0, 1_700_000_000_000, 180.0, 540.0, 42).unwrap();
        assert_eq!(a.points, b.points);
        assert_eq!(a.pace, b.pace);
        check(&a, 1200.0);
        assert!(a
            .points
            .windows(2)
            .all(|p| route::haversine(p[0], p[1]) < 15.0));
    }
    #[test]
    fn invalid_inputs_are_rejected_before_simulation() {
        let route = route::parse(route::DEFAULT_ROUTE).unwrap();
        for (target, min, max) in [
            (f64::NAN, 180.0, 540.0),
            (1200.0, 0.0, 540.0),
            (1200.0, 540.0, 180.0),
            (1200.0, 300.0, 300.0),
        ] {
            assert!(generate(&route, target, 0, min, max, 1).is_err());
        }
        assert!(generate(&[route[0], route[0]], 1200.0, 0, 180.0, 540.0, 1).is_err());
        assert!(
            generate_with_pace(&route, 1200.0, 0, 180.0, 540.0, Some((170.0, 300.0)), 1).is_err()
        );
        assert!(
            generate_with_pace(&route, 1200.0, 0, 180.0, 540.0, Some((360.0, 270.0)), 1).is_err()
        );
    }

    #[test]
    fn dynamic_pace_range_stays_valid_and_slows_naturally_late_in_run() {
        let route = route::parse(route::DEFAULT_ROUTE).unwrap();
        for (p_min, p_max) in [(180.0, 225.0), (270.0, 360.0), (450.0, 540.0)] {
            for seed in 1..=10 {
                let sim = generate_with_pace(
                    &route,
                    2000.0,
                    1_700_000_000_000,
                    180.0,
                    540.0,
                    Some((p_min, p_max)),
                    seed,
                )
                .unwrap();
                assert!(
                    (180..=540).contains(&sim.pace),
                    "pace {} out of [180,540] for range ({p_min},{p_max}) seed {seed}",
                    sim.pace
                );
                let valid_d: f64 = sim
                    .tracks
                    .iter()
                    .filter(|t| t["status"] == "normal")
                    .map(|t| t["distance"].as_f64().unwrap() - 0.01)
                    .sum();
                assert!(
                    valid_d >= 2000.0,
                    "valid_d {valid_d:.1} < 2000 for range ({p_min},{p_max}) seed {seed}"
                );
            }
        }
        // Check progressive fatigue: average second-half pace > first-half pace across 15 seeds
        let mut first_half_paces = Vec::new();
        let mut second_half_paces = Vec::new();
        for seed in 1..=15 {
            let sim = generate_with_pace(
                &route,
                3000.0,
                1_700_000_000_000,
                180.0,
                540.0,
                Some((270.0, 360.0)),
                seed,
            )
            .unwrap();
            let pts: Vec<(Point, i64)> = sim
                .tracks
                .iter()
                .filter(|t| t["status"] == "normal")
                .flat_map(|t| t["points"].as_array().unwrap().iter())
                .map(|p| {
                    (
                        Point {
                            lon: p["latLng"]["longitude"].as_f64().unwrap(),
                            lat: p["latLng"]["latitude"].as_f64().unwrap(),
                        },
                        p["locatetime"].as_i64().unwrap(),
                    )
                })
                .collect();
            let mid = pts.len() / 2;
            let q1 = pts.len() / 8;
            let q3 = pts.len() * 7 / 8;
            let d1: f64 = pts[q1..mid]
                .windows(2)
                .map(|w| route::haversine(w[0].0, w[1].0))
                .sum();
            let t1 = (pts[mid - 1].1 - pts[q1].1) as f64;
            let d2: f64 = pts[mid..q3]
                .windows(2)
                .map(|w| route::haversine(w[0].0, w[1].0))
                .sum();
            let t2 = (pts[q3 - 1].1 - pts[mid].1) as f64;
            first_half_paces.push(t1 / d1);
            second_half_paces.push(t2 / d2);
        }
        let avg1 = first_half_paces.iter().sum::<f64>() / first_half_paces.len() as f64;
        let avg2 = second_half_paces.iter().sum::<f64>() / second_half_paces.len() as f64;
        assert!(
            avg2 > avg1,
            "expected positive-split fatigue (second half {avg2:.1}s/km > first half {avg1:.1}s/km)"
        );
    }
}

#[cfg(test)]
mod conformance {
    use super::*;
    #[test]
    fn complete_seeded_stream_matches_cross_platform_fixture() {
        let fixture: Value =
            serde_json::from_str(include_str!("../../../tests/fixtures/motion-v2.json")).unwrap();
        let input: Vec<_> = fixture["route"]
            .as_array()
            .unwrap()
            .iter()
            .map(|p| Point {
                lon: p[0].as_f64().unwrap(),
                lat: p[1].as_f64().unwrap(),
            })
            .collect();
        for e in fixture["expected"].as_array().unwrap() {
            let out = generate(
                &input,
                1200.0,
                1_700_000_000_000,
                180.0,
                540.0,
                e["seed"].as_i64().unwrap(),
            )
            .unwrap();
            let mut points = Vec::new();
            for t in &out.tracks {
                for p in t["points"].as_array().unwrap() {
                    if points.last() != Some(p) {
                        points.push(p.clone());
                    }
                }
            }
            assert_eq!(
                out.points.len(),
                e["point_count"].as_u64().unwrap() as usize
            );
            assert_eq!(
                out.tracks.len(),
                e["track_count"].as_u64().unwrap() as usize
            );
            assert_eq!(out.pace, e["spavg"].as_i64().unwrap());
            assert!((out.distance - e["distance_m"].as_f64().unwrap()).abs() < 1e-5);
            for (actual, expected) in points.iter().zip(e["points"].as_array().unwrap()) {
                assert_eq!(
                    json!([
                        actual["latLng"]["longitude"],
                        actual["latLng"]["latitude"],
                        actual["locatetime"],
                        actual["step"]
                    ]),
                    *expected
                );
            }
        }
    }
}
