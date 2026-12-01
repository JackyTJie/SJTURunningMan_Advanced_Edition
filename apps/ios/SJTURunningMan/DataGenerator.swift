import Foundation

/// Research simulation v2. Sampling and noise parameters are model assumptions.
enum DataGenerator {
  enum GeneratorError: LocalizedError {
    case invalid(String)
    case insufficientPoints
    var errorDescription: String? {
      switch self {
      case .invalid(let message): return message
      case .insufficientPoints: return "路线坐标点不足，至少需要 2 个点"
      }
    }
  }
  static let jumpThresholdM = 150.0
  private final class Noise {
    private var state: Int64
    init(_ seed: Int64) { state = ((seed % 2_147_483_646) + 2_147_483_646) % 2_147_483_646 + 1 }
    func unit() -> Double {
      state = state * 48_271 % 2_147_483_647
      return Double(state) / 2_147_483_647.0
    }
    func range(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * unit() }
    func normal() -> Double { sqrt(-2.0 * log(unit())) * cos(2.0 * .pi * unit()) }
  }
  private struct XY {
    let x: Double
    let y: Double
    func mix(_ b: XY, _ f: Double) -> XY { XY(x: x + (b.x - x) * f, y: y + (b.y - y) * f) }
    func distance(_ b: XY) -> Double { hypot(b.x - x, b.y - y) }
  }
  private struct Path {
    let vertices: [XY]
    let cumulative: [Double]
    let length: Double
    init(_ input: [XY], _ radius: Double) throws {
      var raw = input
      if raw[0].distance(raw.last!) < 0.01 { raw.removeLast() }
      var rounded: [XY] = []
      for i in raw.indices {
        let a = raw[(i + raw.count - 1) % raw.count]
        let b = raw[i]
        let c = raw[(i + 1) % raw.count]
        let ab = a.distance(b)
        let bc = b.distance(c)
        let dot = ((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (ab * bc)
        if dot < cos(.pi / 12.0) && dot > -0.98 {
          let trim = min(radius, min(ab * 0.45, bc * 0.45))
          let pre = b.mix(a, trim / ab)
          let post = b.mix(c, trim / bc)
          for k in 0...8 {
            let f = Double(k) / 8.0
            rounded.append(pre.mix(b, f).mix(b.mix(post, f), f))
          }
        } else {
          rounded.append(b)
        }
      }
      rounded.append(rounded[0])
      var clean = [rounded[0]]
      for p in rounded.dropFirst() { if clean.last!.distance(p) > 0.001 { clean.append(p) } }
      var acc = [0.0]
      for i in 1..<clean.count { acc.append(acc.last! + clean[i - 1].distance(clean[i])) }
      guard acc.last! >= 1.0 else { throw GeneratorError.invalid("路线长度不足 1 m") }
      vertices = clean
      cumulative = acc
      length = acc.last!
    }
    func at(_ position: Double) -> XY {
      let s = (position.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(
        dividingBy: length)
      var lo = 0
      var hi = cumulative.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if cumulative[mid] <= s { lo = mid + 1 } else { hi = mid }
      }
      let i = max(0, min(lo - 1, vertices.count - 2))
      return vertices[i].mix(
        vertices[i + 1], (s - cumulative[i]) / (cumulative[i + 1] - cumulative[i]))
    }
    func tangent(_ s: Double, _ dir: Double) -> XY {
      let a = at(s - dir * 0.5)
      let b = at(s + dir * 0.5)
      let d = a.distance(b)
      if d >= 0.2 {
        return XY(x: (b.x - a.x) / d, y: (b.y - a.y) / d)
      }
      let wrapped = (s.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(
        dividingBy: length)
      var lo = 0
      var hi = cumulative.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if cumulative[mid] <= wrapped { lo = mid + 1 } else { hi = mid }
      }
      let i = max(0, min(lo - 1, vertices.count - 2))
      let p0 = vertices[i]
      let p1 = vertices[i + 1]
      let segD = max(p0.distance(p1), 1e-9)
      return XY(x: dir * (p1.x - p0.x) / segD, y: dir * (p1.y - p0.y) / segD)
    }
  }
  private struct Sample {
    let p: Coord
    let time: Int64
    let step: Int
    var state = 0
  }
  static func correct(_ coordinates: [Coord]) -> [Coord] {
    coordinates.map { p in
      let x = p.lon - 0.0065
      let y = p.lat - 0.006
      let xpi = Double.pi * 3000.0 / 180.0
      let z = hypot(x, y) - 0.00002 * sin(y * xpi)
      let theta = atan2(y, x) - 0.000003 * cos(x * xpi)
      return Coord(lon: z * cos(theta), lat: z * sin(theta))
    }
  }
  private static func distance(_ a: Coord, _ b: Coord) -> Double {
    GpsUtil.haversineDistance(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
  }
  static func routeDistance(_ coordinates: [Coord]) -> Double {
    zip(coordinates, coordinates.dropFirst()).reduce(0.0) { $0 + distance($1.0, $1.1) }
  }
  static func correctedRouteDistance(_ coordinates: [Coord]) -> Double {
    routeDistance(correct(coordinates))
  }
  private static func classify(_ samples: [Sample], _ rules: PointRules) -> Int {
    if samples.count < 3 { return 0 }
    let win = Array(samples.suffix(20))
    let d = zip(win, win.dropFirst()).reduce(0.0) { $0 + distance($1.0.p, $1.1.p) }
    if d < 1.0 { return 1 }
    let pace = Double(win.last!.time - win[0].time) / d
    return pace > Double(rules.spmax) ? 1 : pace < Double(rules.spmin) ? 2 : 0
  }
  private static func fmt(_ value: Double) -> String {
    var text = String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value)
    while text.last == "0" { text.removeLast() }
    if text.last == "." { text.removeLast() }
    return text
  }
  private static func point(_ p: Sample) -> [String: Any] {
    [
      "latLng": ["latitude": p.p.lat, "longitude": p.p.lon],
      "location": "\(fmt(p.p.lon)),\(fmt(p.p.lat))",
      "locatetime": p.time, "step": p.step,
    ]
  }
  private static func track(_ samples: [Sample], _ state: Int, _ stop: Bool = false) -> [String:
    Any]
  {
    let d = 0.01 + zip(samples, samples.dropFirst()).reduce(0.0) { $0 + distance($1.0.p, $1.1.p) }
    return [
      "counts": samples.count, "distance": d,
      "duration": Int((samples.last!.time - samples[0].time) / 1000),
      "points": samples.map(point), "status": stop ? "stop" : state == 0 ? "normal" : "invalid",
      "trid": UUID().uuidString, "tstate": state,
    ]
  }
  private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
    min(max(v, lo), hi)
  }

  // intervalSeconds remains source-compatible; v2 uses a 1 Hz hidden grid and 1/2 s observations.
  static func generate(
    coordinates: [Coord], userId: String, targetDistanceM: Double, startTimeMs: Int64,
    intervalSeconds: Int = 3, rules: PointRules = .default, truncateToTarget: Bool = true,
    seed: Int64 = Int64.random(in: 1..<2_147_483_647),
    paceMinSec: Int? = nil, paceMaxSec: Int? = nil,
    log: (LogLevel, String) -> Void
  ) throws -> RunOutcome {
    guard (2...30_000).contains(coordinates.count),
      coordinates.allSatisfy({
        $0.lon.isFinite && $0.lat.isFinite && abs($0.lon) <= 180 && abs($0.lat) <= 85
      }),
      targetDistanceM.isFinite, (100.0...50_000.0).contains(targetDistanceM),
      (0...8_000_000_000_000).contains(startTimeMs), rules.spmin > 0, rules.spmax >= rules.spmin
    else { throw GeneratorError.invalid("路线、距离、时间或配速规则无效") }
    let hasCustomPace = paceMinSec != nil && paceMaxSec != nil
    if let pMin = paceMinSec, let pMax = paceMaxSec {
      guard (180...540).contains(pMin), (180...540).contains(pMax), pMin <= pMax else {
        throw GeneratorError.invalid("动态配速区间应在 3'00\"–9'00\"/km 之间")
      }
    }
    let target =
      truncateToTarget ? targetDistanceM : max(targetDistanceM, correctedRouteDistance(coordinates))
    guard target <= 50_000 else { throw GeneratorError.invalid("完整路线超过模拟距离上限") }
    let low = max(1000.0 / Double(rules.spmax) + 0.15, 0.5)
    let high = min(1000.0 / Double(rules.spmin) - 0.15, 5.2)
    guard low < high else { throw GeneratorError.invalid("配速规则没有可用的模拟速度区间") }
    let corrected = correct(coordinates)
    let origin = corrected[0]
    let scaleY = 6_371_000.0 * .pi / 180.0
    let scaleX = scaleY * cos(origin.lat * .pi / 180.0)
    var raw: [XY] = []
    for p in corrected {
      let p = XY(x: (p.lon - origin.lon) * scaleX, y: (p.lat - origin.lat) * scaleY)
      if raw.isEmpty || raw.last!.distance(p) >= 0.01 { raw.append(p) }
    }
    guard raw.count >= 2 else { throw GeneratorError.invalid("路线至少需要两个不同的点") }
    let closed = raw[0].distance(raw.last!) <= 15.0
    if !closed { raw.append(contentsOf: Array(raw.reversed().dropFirst())) }
    let rng = Noise(seed)
    let path = try Path(raw, rng.range(3.0, 8.0))
    let offset = closed ? rng.range(0.0, path.length) : rng.range(0.0, min(25.0, path.length / 4.0))
    let dir = closed && rng.unit() < 0.5 ? -1.0 : 1.0
    let rawSafeLow = max(1000.0 / Double(rules.spmax) + 0.18, 0.5)
    let rawSafeHigh = min(1000.0 / Double(rules.spmin) - 0.18, 5.2)
    let safeLow = rawSafeLow < rawSafeHigh ? rawSafeLow : low
    let safeHigh = rawSafeLow < rawSafeHigh ? rawSafeHigh : high
    let base: Double
    let drift: Double
    let customEndV: Double?
    if hasCustomPace, let pMin = paceMinSec, let pMax = paceMaxSec {
      let vSlow = clamp(1000.0 / Double(pMax), safeLow, safeHigh)
      let vFast = clamp(1000.0 / Double(pMin), safeLow, safeHigh)
      let vLo = min(vSlow, vFast)
      let vHi = max(vSlow, vFast)
      let span = vHi - vLo
      let vStart = vLo + span * rng.range(0.55, 0.88)
      let fatigueDrop = rng.range(0.035, 0.085)
      let vFloor = min(vStart, max(vLo + 0.08 * span, safeLow + 0.06))
      base = vStart
      drift = 0.0
      customEndV = max(vStart * (1.0 - fatigueDrop), vFloor)
    } else {
      base = clamp(rng.range(2.75, 3.55), low, high)
      drift = rng.range(-0.04, 0.03)
      customEndV = nil
    }
    let stopGoal = target + rng.range(15.0, 60.0)
    let wait = rng.unit() < 0.3 ? floor(rng.range(3.0, 11.0)) : 0.0
    let warm = floor(rng.range(3.0, 8.0))
    let cool = floor(rng.range(4.0, 9.0))
    let coolTarget = rng.range(0.4, 0.85)
    let lane = rng.range(-1.8, 1.8)
    let wave = rng.range(200.0, 400.0)
    let amplitude = rng.range(0.4, 0.8)
    let alpha = rng.range(0.06, 0.10)
    let sigma = customEndV != nil ? rng.range(0.14, 0.20) * clamp(base / 3.1, 0.75, 1.12) : rng.range(0.14, 0.20)
    let cadence = min(rng.range(2.68, 2.95), base / 1.03 - 0.24 * (base - 3.0))
    let lateralSigma = rng.range(0.8, 1.4)
    let forwardSigma = rng.range(0.35, 0.7)
    let skip = rng.range(0.22, 0.33)
    let phase = Int64(floor(rng.range(0.0, 1000.0)))
    let firstDelay: Int64 = rng.unit() < 0.3 ? Int64(floor(rng.range(150.0, 320.0) + 0.5)) : 0
    let turnCoeff = rng.range(0.12, 0.22)
    let slow = rng.unit() < 0.2
    let slowAt = rng.range(0.4, 0.6) * stopGoal
    let slowFor = floor(rng.range(6.0, 13.0))
    let slowSpeed = customEndV != nil ? min(max(rng.range(1.4, 1.9), safeLow + 0.04), base * 0.88) : rng.range(1.4, 1.9)
    var slowStarted: Double?
    var cooling: (Double, Double)?
    var s = 0.0
    var v = wait > 0.0 ? 0.0 : 0.5
    var steps = 0.0
    var reported = 0
    var cadenceNoise = 0.0
    var lateral = 0.0
    var forward = 0.0
    var history: [XY] = []
    var samples: [Sample] = []
    var valid = 0.0
    var next = 0
    var lastGap = 1
    for n in 0..<50_000 {
      let time = Double(n)
      if slow && slowStarted == nil && s >= slowAt { slowStarted = time }
      if n > 0 {
        if time <= wait {
          v = 0.0
        } else {
          let runTime = time - wait
          if wait > 0.0 && runTime == 1.0 { v = 0.5 }
          let progress = min(runTime / warm, 1.0)
          let ramp = progress * progress * (3.0 - 2.0 * progress)
          let frac = clamp(s / stopGoal, 0.0, 1.0)
          let cruise = customEndV.map { base - (base - $0) * pow(frac, 1.35) } ?? (base * (1.0 + drift * frac))
          var envelope = 0.5 + (cruise - 0.5) * ramp
          if let t = slowStarted {
            let elapsed = time - t
            if elapsed < slowFor {
              let fade = min(min(elapsed / 2.0, (slowFor - elapsed) / 2.0), 1.0)
              envelope += (slowSpeed - envelope) * fade
            }
          }
          let stepAlpha: Double
          if let (t, startV) = cooling {
            let f = min((time - t) / cool, 1.0)
            let smoothF = f * f * (3.0 - 2.0 * f)
            envelope = startV + (coolTarget - startV) * smoothF
            stepAlpha = 0.35
          } else {
            stepAlpha = alpha
          }
          let pos = offset + dir * s
          let a = path.tangent(pos, dir)
          let b = path.tangent(pos + dir * 5.0, dir)
          let angle = acos(clamp(a.x * b.x + a.y * b.y, -1.0, 1.0))
          let desired = envelope * (1.0 - turnCoeff * min(angle / (.pi / 2.0), 1.0))
          let old = v
          let vLoClamp = (customEndV != nil && progress >= 1.0 && cooling == nil) ? max(safeLow * 0.90, 0.1) : 0.1
          let vHiClamp = (customEndV != nil && progress >= 1.0 && cooling == nil) ? min(safeHigh * 1.03, 5.2) : 5.2
          v = clamp(v + stepAlpha * (desired - v) + sigma * rng.normal(), vLoClamp, vHiClamp)
          s += (old + v) / 2.0
          cadenceNoise = 0.85 * cadenceNoise + 0.06 * rng.normal()
          let freq =
            v >= 1.8
            ? clamp(cadence + 0.24 * (v - 3.0) + cadenceNoise, 2.3, 3.3)
            : v >= 0.4 ? 1.4 + 0.45 * v : 0.0
          steps += freq
          if rng.unit() >= 0.08 { reported = Int(floor(steps)) }
        }
      }
      lateral = 0.92 * lateral + lateralSigma * sqrt(1.0 - 0.92 * 0.92) * rng.normal()
      forward = 0.95 * forward + forwardSigma * sqrt(1.0 - 0.95 * 0.95) * rng.normal()
      let pos = offset + dir * s
      let center = path.at(pos)
      let tangent = path.tangent(pos, dir)
      let wrappedPos = (pos.truncatingRemainder(dividingBy: path.length) + path.length)
        .truncatingRemainder(dividingBy: path.length)
      let basisSign = (!closed && wrappedPos >= path.length * 0.5) ? -1.0 : 1.0
      let bx = tangent.x * basisSign
      let by = tangent.y * basisSign
      let side = lane + amplitude * sin(2.0 * .pi * s / wave) + lateral
      let x = center.x - side * by + forward * bx
      let y = center.y + side * bx + forward * by
      let observation = XY(x: x + 0.08 * rng.normal(), y: y + 0.08 * rng.normal())
      if history.isEmpty { history = [observation, observation] }
      let filtered = XY(
        x: 0.15 * history[0].x + 0.70 * history[1].x + 0.15 * observation.x,
        y: 0.15 * history[0].y + 0.70 * history[1].y + 0.15 * observation.y)
      history[0] = history[1]
      history[1] = observation
      if n == next {
        let jitter: Int64
        if n == 0 {
          jitter = firstDelay
        } else {
          let scale = rng.unit() < 0.95 ? 7.0 : 24.0
          jitter = Int64(floor(clamp(scale * rng.normal(), -55.0, 55.0) + 0.5))
        }
        let p = Coord(
          lon: floor((origin.lon + filtered.x / scaleX) * 1e7 + 0.5) / 1e7,
          lat: floor((origin.lat + filtered.y / scaleY) * 1e7 + 0.5) / 1e7)
        samples.append(
          Sample(p: p, time: startTimeMs + phase + Int64(n) * 1000 + jitter, step: reported))
        let state = classify(samples, rules)
        let i = samples.count - 1
        samples[i].state = state
        if i >= 2 && state == 0 { valid += distance(samples[i - 1].p, p) }
        if cooling == nil && valid >= stopGoal { cooling = (time, v) }
        if let (t, _) = cooling, time - t >= cool, v <= 0.9 { break }
        if n == 0 && firstDelay > 0 {
          lastGap = 1
        } else {
          lastGap = rng.unit() < (lastGap == 2 ? 0.85 * skip : skip) ? 2 : 1
        }
        next = n + lastGap
      }
      if n == 49_999 { throw GeneratorError.invalid("模拟达到时间上限，无法满足有效距离") }
    }
    if samples.count >= 3 && samples[2].state != 0 {
      let initState = samples[2].state
      samples[0].state = initState
      samples[1].state = initState
    }
    var tracks: [[String: Any]] = []
    var from = 0
    var state = samples[1].state
    for i in 2..<samples.count {
      if samples[i].state != state {
        tracks.append(track(Array(samples[from..<i]), state))
        from = i - 1
        state = samples[i].state
      }
    }
    tracks.append(track(Array(samples[from...]), state))
    let totalD = tracks.reduce(0.0) { $0 + ($1["distance"] as! Double) }
    let totalT = tracks.reduce(0) { $0 + ($1["duration"] as! Int) }
    let pace = Int(floor(Double(totalT) / ((totalD + 0.01) / 1000.0)))
    tracks.append(track([samples.last!], 0, true))
    let coords = samples.map(\.p)
    let actual = routeDistance(coords)
    let duration = Int((samples.last!.time - samples[0].time) / 1000)
    let gaps = zip(coords, coords.dropFirst()).map { distance($0.0, $0.1) }
    let payload: [[String: Any]] = [
      [
        "fravg": 0, "id": rules.id, "sid": UUID().uuidString,
        "signpoints": [Any](), "spavg": pace, "state": "0", "tracks": tracks, "userId": userId,
      ]
    ]
    log(.info, "运动仿真 v2：\(samples.count) 点，\(tracks.count) 段，有效距离 \(String(format:"%.2f",valid))m")
    return RunOutcome(
      payload: payload, distanceM: actual, durationSec: duration, pointCount: samples.count,
      segmentCount: tracks.count, maxSegmentM: gaps.max() ?? 0.0,
      jumpCount: gaps.filter { $0 > jumpThresholdM }.count,
      startEndDistanceM: distance(coords[0], coords.last!),
      samples: samples.map {
        TrackSample(longitude: $0.p.lon, latitude: $0.p.lat, timeMs: $0.time)
      },
      paceMinPerKm: Double(duration) / (actual / 1000.0) / 60.0)
  }

  /// 本地离线几何智能拟合：识别操场椭圆跑道或道路转弯圆角化并均匀补点，输入输出保持 BD09。
  static func smartFit(_ points: [Coord], spacingM: Double = 6.0) -> [Coord] {
    guard points.count >= 2 else { return points }
    let spacing = clamp(spacingM, 2.0, 20.0)
    let origin = points[0]
    let sy = 6_371_000.0 * .pi / 180.0
    let sx = sy * max(cos(origin.lat * .pi / 180.0), 1e-6)
    let xy = points.map { XY(x: ($0.lon - origin.lon) * sx, y: ($0.lat - origin.lat) * sy) }
    let fitted = tryFitStadiumXy(xy, spacing) ?? fitRoadCornersXy(xy, spacing)
    return fitted.map { Coord(lon: origin.lon + $0.x / sx, lat: origin.lat + $0.y / sy) }
  }

  private static func resampleXy(_ pts: [XY], _ spacing: Double) -> [XY] {
    guard pts.count >= 2 else { return pts }
    var out = [pts[0]]
    var acc = 0.0
    for i in 0..<(pts.count - 1) {
      var curA = pts[i]
      let b = pts[i + 1]
      let d = curA.distance(b)
      if d < 1e-6 { continue }
      var rem = d
      while acc + rem >= spacing {
        let need = spacing - acc
        let f = need / rem
        let next = curA.mix(b, f)
        out.append(next)
        curA = next
        rem -= need
        acc = 0.0
      }
      acc += rem
    }
    if let tail = pts.last, tail.distance(out.last!) > 0.5 { out.append(tail) }
    return out
  }

  private static func tryFitStadiumXy(_ xy: [XY], _ spacing: Double) -> [XY]? {
    guard xy.count >= 6 else { return nil }
    var raw = xy
    let closeDist = raw[0].distance(raw.last!)
    guard closeDist <= 35.0 else { return nil }
    if closeDist < 2.0 && raw.count > 3 { raw.removeLast() }
    let n = raw.count
    var perim = 0.0; var area2 = 0.0
    for i in 0..<n {
      let a = raw[i]; let b = raw[(i + 1) % n]
      perim += a.distance(b)
      area2 += a.x * b.y - b.x * a.y
    }
    guard (240.0...620.0).contains(perim) else { return nil }
    let ccw = area2 >= 0.0
    var uniform = resampleXy(raw + [raw[0]], 4.0)
    if uniform.count > 2 { uniform.removeLast() }
    let uLen = Double(uniform.count)
    let mx = uniform.reduce(0.0) { $0 + $1.x } / uLen
    let my = uniform.reduce(0.0) { $0 + $1.y } / uLen
    var cxx = 0.0; var cxy = 0.0; var cyy = 0.0
    for p in uniform {
      let dx = p.x - mx; let dy = p.y - my
      cxx += dx * dx; cxy += dx * dy; cyy += dy * dy
    }
    let theta = 0.5 * atan2(2.0 * cxy, cxx - cyy)
    let ux = cos(theta); let uy = sin(theta)
    let vx = -uy; let vy = ux
    var uMin = Double.infinity; var uMax = -Double.infinity
    var vMin = Double.infinity; var vMax = -Double.infinity
    let uv: [XY] = raw.map { p in
      let dx = p.x - mx; let dy = p.y - my
      let pu = dx * ux + dy * uy; let pv = dx * vx + dy * vy
      uMin = min(uMin, pu); uMax = max(uMax, pu)
      vMin = min(vMin, pv); vMax = max(vMax, pv)
      return XY(x: pu, y: pv)
    }
    let uCenter = (uMin + uMax) * 0.5
    let vCenter = (vMin + vMax) * 0.5
    var r = (vMax - vMin) * 0.5
    let h = max(0.0, (uMax - uMin) - (vMax - vMin)) * 0.5
    guard (22.0...62.0).contains(r), (12.0...85.0).contains(h) else { return nil }
    func signedDist(_ p: XY, _ radius: Double) -> Double {
      let lu = p.x - uCenter; let lv = p.y - vCenter
      return abs(lu) <= h ? abs(lv) - radius : hypot(abs(lu) - h, lv) - radius
    }
    r = max(15.0, r + uv.reduce(0.0) { $0 + signedDist($1, r) } / Double(uv.count))
    let rmse = sqrt(uv.reduce(0.0) { let e = signedDist($1, r); return $0 + e * e } / Double(uv.count))
    let stadiumPerim = 4.0 * h + 2.0 * .pi * r
    guard rmse <= 11.5, abs(stadiumPerim - perim) / stadiumPerim <= 0.22 else { return nil }
    let cx = mx + uCenter * ux + vCenter * vx
    let cy = my + uCenter * uy + vCenter * vy
    func localToWorld(_ lu: Double, _ lv: Double) -> XY {
      XY(x: cx + lu * ux + lv * vx, y: cy + lu * uy + lv * vy)
    }
    let arcLen = .pi * r
    let seg1 = 2.0 * h; let seg2 = 2.0 * h + arcLen; let seg3 = 4.0 * h + arcLen
    func stadiumAt(_ s: Double) -> XY {
      let w = (s.truncatingRemainder(dividingBy: stadiumPerim) + stadiumPerim)
        .truncatingRemainder(dividingBy: stadiumPerim)
      if w < seg1 { return localToWorld(-h + w, -r) }
      if w < seg2 { let a = -.pi * 0.5 + (w - seg1) / r; return localToWorld(h + r * cos(a), r * sin(a)) }
      if w < seg3 { return localToWorld(h - (w - seg2), r) }
      let a = .pi * 0.5 + (w - seg3) / r
      return localToWorld(-h + r * cos(a), r * sin(a))
    }
    let count = max(24, Int((stadiumPerim / spacing).rounded()))
    var bestS = 0.0; var bestD = Double.infinity
    for m in 0..<(count * 2) {
      let cand = stadiumPerim * Double(m) / Double(count * 2)
      let d = stadiumAt(cand).distance(raw[0])
      if d < bestD { bestD = d; bestS = cand }
    }
    return (0...count).map { j in
      let delta = stadiumPerim * Double(j) / Double(count)
      return stadiumAt(ccw ? bestS + delta : bestS - delta)
    }
  }

  private static func fitRoadCornersXy(_ xy: [XY], _ spacing: Double) -> [XY] {
    let closed = xy.count >= 3 && xy[0].distance(xy.last!) <= 25.0
    var raw = xy
    if closed && raw[0].distance(raw.last!) < 1.0 { raw.removeLast() }
    let n = raw.count
    var dense: [XY] = []
    for i in 0..<n {
      if !closed && (i == 0 || i == n - 1) { dense.append(raw[i]); continue }
      let a = raw[(i + n - 1) % n]; let b = raw[i]; let c = raw[(i + 1) % n]
      let ab = a.distance(b); let bc = b.distance(c)
      if ab < 0.5 || bc < 0.5 { dense.append(b); continue }
      let dot = clamp(((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (ab * bc), -1.0, 1.0)
      let turnAngle = acos(dot)
      if turnAngle > 10.0 * .pi / 180.0 && turnAngle < 155.0 * .pi / 180.0 {
        let targetR = turnAngle <= 45.0 * .pi / 180.0 ? 12.0 : 8.0
        let trim = min(targetR, min(ab * 0.45, bc * 0.45))
        let pre = b.mix(a, trim / ab); let post = b.mix(c, trim / bc)
        for k in 0...10 {
          let f = Double(k) / 10.0; let u = 1.0 - f
          dense.append(XY(x: u * u * pre.x + 2 * u * f * b.x + f * f * post.x,
                          y: u * u * pre.y + 2 * u * f * b.y + f * f * post.y))
        }
      } else {
        dense.append(b)
      }
    }
    if closed && !dense.isEmpty { dense.append(dense[0]) }
    return resampleXy(dense, spacing)
  }
}
