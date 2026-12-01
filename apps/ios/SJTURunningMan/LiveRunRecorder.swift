//
//  LiveRunRecorder.swift
//  SJTURunningMan
//
//  实时 GPS 跑步轨迹采集器：负责 WGS84->GCJ02 转换、飘点过滤、暂停分段、步数估算、规则校验与上传 payload 构造。
//

import Foundation

enum LiveRunStage: Equatable {
    case countdown
    case running
    case paused
    case finished
}

enum GpsSignalLevel: Equatable {
    case searching
    case strong
    case medium
    case weak

    var label: String {
        switch self {
        case .searching: return "GPS 搜索中"
        case .strong: return "GPS 强"
        case .medium: return "GPS 中"
        case .weak: return "GPS 弱"
        }
    }
}

struct RecordedPoint: Equatable {
    let lonGcj: Double
    let latGcj: Double
    let timeMs: Int64
    let step: Int
    let segmentIndex: Int
}

struct RecordedRunSummary {
    let startedAtMs: Int64
    let endedAtMs: Int64
    let distanceM: Double
    let durationSec: Int
    let avgPaceSecPerKm: Int
    let steps: Int
    let caloriesKcal: Int
    let points: [RecordedPoint]
    let maxJumpM: Double
    let defaultRouteName: String
    let ruleIssues: [String]

    var isRuleCompliant: Bool { ruleIssues.isEmpty }
    var canUpload: Bool { points.count >= 2 && distanceM >= 10.0 }
    var canSaveRoute: Bool { points.count >= 2 && distanceM >= 1.0 }

    func toTrackSamples() -> [TrackSample] {
        points.map { TrackSample(longitude: $0.lonGcj, latitude: $0.latGcj, timeMs: $0.timeMs) }
    }

    func toBd09RouteCoordinates() -> [Coord] {
        points.map { GpsUtil.gcj02ToBd09(lon: $0.lonGcj, lat: $0.latGcj) }
    }

    func buildUploadPayload(userId: String, rules: PointRules = .default) -> [[String: Any]] {
        let grouped = Dictionary(grouping: points, by: { $0.segmentIndex })
        var tracks: [[String: Any]] = []
        var prevSegLast: RecordedPoint? = nil
        for segIndex in grouped.keys.sorted() {
            guard let rawSegPoints = grouped[segIndex], !rawSegPoints.isEmpty else { continue }
            var segPoints = rawSegPoints
            if let prev = prevSegLast {
                let dt = rawSegPoints[0].timeMs - prev.timeMs
                let gap = GpsUtil.haversineDistance(
                    lat1: prev.latGcj, lon1: prev.lonGcj,
                    lat2: rawSegPoints[0].latGcj, lon2: rawSegPoints[0].lonGcj
                )
                if dt >= 0 && dt <= 15_000 && gap < 150.0 {
                    segPoints = [prev] + rawSegPoints
                }
            }
            var segDist = 0.0
            if segPoints.count >= 2 {
                for i in 1..<segPoints.count {
                    segDist += GpsUtil.haversineDistance(
                        lat1: segPoints[i - 1].latGcj, lon1: segPoints[i - 1].lonGcj,
                        lat2: segPoints[i].latGcj, lon2: segPoints[i].lonGcj
                    )
                }
            }
            let segDuration = max(1, Int((segPoints.last!.timeMs - segPoints.first!.timeMs) / 1000))
            let segPace = segDist >= 1.0 ? Double(segDuration) * 1000.0 / segDist : 0.0
            let state: Int
            if segDist < 1.0 || segPace > Double(rules.spmax) {
                state = 1
            } else if segPace < Double(rules.spmin) {
                state = 2
            } else {
                state = 0
            }
            let pointMaps: [[String: Any]] = segPoints.map { pt in
                [
                    "latLng": ["latitude": pt.latGcj, "longitude": pt.lonGcj],
                    "location": "\(fmtCoord(pt.lonGcj)),\(fmtCoord(pt.latGcj))",
                    "locatetime": pt.timeMs,
                    "step": pt.step
                ]
            }
            tracks.append([
                "counts": segPoints.count,
                "distance": 0.01 + segDist,
                "duration": segDuration,
                "points": pointMaps,
                "status": state == 0 ? "normal" : "invalid",
                "trid": UUID().uuidString,
                "tstate": state
            ])
            prevSegLast = rawSegPoints.last
        }
        if let lastPt = points.last {
            tracks.append([
                "counts": 1,
                "distance": 0.01,
                "duration": 0,
                "points": [[
                    "latLng": ["latitude": lastPt.latGcj, "longitude": lastPt.lonGcj],
                    "location": "\(fmtCoord(lastPt.lonGcj)),\(fmtCoord(lastPt.latGcj))",
                    "locatetime": lastPt.timeMs,
                    "step": lastPt.step
                ]],
                "status": "stop",
                "trid": UUID().uuidString,
                "tstate": 0
            ])
        }
        let runId = rules.id == 6 ? 9 : rules.id
        return [[
            "fravg": 0,
            "id": runId,
            "sid": UUID().uuidString,
            "signpoints": [Any](),
            "spavg": avgPaceSecPerKm,
            "state": "0",
            "tracks": tracks,
            "userId": userId
        ]]
    }

    private func fmtCoord(_ value: Double) -> String {
        var str = String(format: "%.7f", value)
        while str.contains(".") && (str.hasSuffix("0") || str.hasSuffix(".")) {
            let removed = str.removeLast()
            if removed == "." { break }
        }
        return str
    }
}

struct LiveRunSnapshot {
    var stage: LiveRunStage = .countdown
    var distanceM: Double = 0
    var activeElapsedMs: Int64 = 0
    var currentPaceSecPerKm: Int? = nil
    var steps: Int = 0
    var caloriesKcal: Int = 0
    var signalLevel: GpsSignalLevel = .searching
    var accuracyM: Double? = nil
    var currentPoint: TrackSample? = nil
    var pathSamples: [TrackSample] = []
}

@MainActor
final class LiveRunRecorder {
    private var stage: LiveRunStage = .countdown
    private var startedAtMs: Int64 = 0
    private var activeAccumulatedMs: Int64 = 0
    private var activeSegmentStartClockMs: Int64 = 0
    private var distanceM: Double = 0
    private var steps: Int = 0
    private var segmentIndex: Int = 0
    private var breakSegmentOnNextPoint = false

    private var lastRawDisplayPoint: TrackSample?
    private var lastRecordedPoint: RecordedPoint?
    private var lastAccuracyM: Double?
    private var signalLevel: GpsSignalLevel = .searching
    private var points: [RecordedPoint] = []

    nonisolated private static func nowMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    @discardableResult
    func beginRunning(nowMs: Int64 = nowMillis()) -> LiveRunSnapshot {
        stage = .running
        if startedAtMs == 0 { startedAtMs = nowMs }
        activeSegmentStartClockMs = nowMs
        if let displayPt = lastRawDisplayPoint, points.isEmpty {
            let first = RecordedPoint(
                lonGcj: displayPt.longitude,
                latGcj: displayPt.latitude,
                timeMs: nowMs,
                step: 0,
                segmentIndex: segmentIndex
            )
            points.append(first)
            lastRecordedPoint = first
        }
        return snapshot(nowMs: nowMs)
    }

    @discardableResult
    func pause(nowMs: Int64 = nowMillis()) -> LiveRunSnapshot {
        if stage == .running {
            activeAccumulatedMs += max(0, nowMs - activeSegmentStartClockMs)
            stage = .paused
            breakSegmentOnNextPoint = true
        }
        return snapshot(nowMs: nowMs)
    }

    @discardableResult
    func resume(nowMs: Int64 = nowMillis()) -> LiveRunSnapshot {
        if stage == .paused {
            stage = .running
            activeSegmentStartClockMs = nowMs
            breakSegmentOnNextPoint = true
        }
        return snapshot(nowMs: nowMs)
    }

    @discardableResult
    func onLocation(
        lonWgs84: Double,
        latWgs84: Double,
        accuracyM: Double?,
        timestampMs: Int64 = nowMillis()
    ) -> LiveRunSnapshot {
        guard lonWgs84.isFinite, latWgs84.isFinite,
              abs(lonWgs84) <= 180.0, abs(latWgs84) <= 85.0 else {
            return snapshot(nowMs: timestampMs)
        }
        if let acc = accuracyM, acc.isFinite, acc >= 0 {
            lastAccuracyM = acc
            if acc <= 15 {
                signalLevel = .strong
            } else if acc <= 35 {
                signalLevel = .medium
            } else {
                signalLevel = .weak
            }
        } else {
            lastAccuracyM = nil
            signalLevel = .medium
        }

        let gcj = GpsUtil.wgs84ToGcj02(lon: lonWgs84, lat: latWgs84)
        lastRawDisplayPoint = TrackSample(longitude: gcj.lon, latitude: gcj.lat, timeMs: timestampMs)

        guard stage == .running else {
            return snapshot(nowMs: timestampMs)
        }

        if !points.isEmpty, let acc = lastAccuracyM, acc > 50 {
            return snapshot(nowMs: timestampMs)
        }

        guard let prev = lastRecordedPoint else {
            let first = RecordedPoint(
                lonGcj: gcj.lon,
                latGcj: gcj.lat,
                timeMs: timestampMs,
                step: steps,
                segmentIndex: segmentIndex
            )
            points.append(first)
            lastRecordedPoint = first
            return snapshot(nowMs: timestampMs)
        }

        if breakSegmentOnNextPoint {
            breakSegmentOnNextPoint = false
            let resumeJump = GpsUtil.haversineDistance(
                lat1: prev.latGcj, lon1: prev.lonGcj,
                lat2: gcj.lat, lon2: gcj.lon
            )
            let currentSegCount = points.filter { $0.segmentIndex == segmentIndex }.count
            if resumeJump > 20.0 || currentSegCount >= 2 {
                segmentIndex += 1
            }
            let resumed = RecordedPoint(
                lonGcj: gcj.lon,
                latGcj: gcj.lat,
                timeMs: timestampMs,
                step: steps,
                segmentIndex: segmentIndex
            )
            points.append(resumed)
            lastRecordedPoint = resumed
            return snapshot(nowMs: timestampMs)
        }

        let dtMs = timestampMs - prev.timeMs
        let segDist = GpsUtil.haversineDistance(
            lat1: prev.latGcj, lon1: prev.lonGcj,
            lat2: gcj.lat, lon2: gcj.lon
        )
        if dtMs < 900 && segDist < 2.0 {
            return snapshot(nowMs: timestampMs)
        }
        let dtSec = max(0.5, Double(dtMs) / 1000.0)
        let speedMps = segDist / dtSec
        if speedMps > 12.0 && segDist > 80.0 {
            return snapshot(nowMs: timestampMs)
        }
        if segDist < 1.2 {
            if dtMs >= 3000 {
                let stay = RecordedPoint(
                    lonGcj: gcj.lon,
                    latGcj: gcj.lat,
                    timeMs: timestampMs,
                    step: steps,
                    segmentIndex: segmentIndex
                )
                points.append(stay)
                lastRecordedPoint = stay
            }
            return snapshot(nowMs: timestampMs)
        }

        distanceM += segDist
        let strideM: Double
        if speedMps >= 3.8 {
            strideM = 1.08
        } else if speedMps >= 2.8 {
            strideM = 0.96
        } else if speedMps >= 1.8 {
            strideM = 0.85
        } else {
            strideM = 0.72
        }
        steps += max(1, Int((segDist / strideM).rounded()))
        if points.filter({ $0.segmentIndex == segmentIndex }).count >= 180 {
            segmentIndex += 1
        }
        let next = RecordedPoint(
            lonGcj: gcj.lon,
            latGcj: gcj.lat,
            timeMs: timestampMs,
            step: steps,
            segmentIndex: segmentIndex
        )
        points.append(next)
        lastRecordedPoint = next
        return snapshot(nowMs: timestampMs)
    }

    func finish(nowMs: Int64 = nowMillis()) -> RecordedRunSummary {
        if stage == .running {
            activeAccumulatedMs += max(0, nowMs - activeSegmentStartClockMs)
        }
        stage = .finished
        let endMs = startedAtMs > 0 ? nowMs : Self.nowMillis()
        let startMs = startedAtMs > 0 ? startedAtMs : endMs
        let durationSec = max(0, Int(activeAccumulatedMs / 1000))
        let avgPace = (distanceM >= 10.0 && durationSec > 0)
            ? Int((Double(durationSec) * 1000.0 / distanceM).rounded())
            : 0
        var maxJump = 0.0
        if points.count >= 2 {
            for i in 1..<points.count where points[i].segmentIndex == points[i - 1].segmentIndex {
                let d = GpsUtil.haversineDistance(
                    lat1: points[i - 1].latGcj, lon1: points[i - 1].lonGcj,
                    lat2: points[i].latGcj, lon2: points[i].lonGcj
                )
                maxJump = max(maxJump, d)
            }
        }
        let issues = Self.evaluateRuleIssues(
            distanceM: distanceM,
            avgPaceSecPerKm: avgPace,
            pointCount: points.count,
            maxJumpM: maxJump
        )
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        let defaultName = "自由跑 \(formatter.string(from: Date(timeIntervalSince1970: Double(startMs) / 1000.0)))"
        return RecordedRunSummary(
            startedAtMs: startMs,
            endedAtMs: endMs,
            distanceM: distanceM,
            durationSec: durationSec,
            avgPaceSecPerKm: avgPace,
            steps: steps,
            caloriesKcal: Int(((distanceM / 1000.0) * 62.0).rounded()),
            points: points,
            maxJumpM: maxJump,
            defaultRouteName: defaultName,
            ruleIssues: issues
        )
    }

    func snapshot(nowMs: Int64 = nowMillis()) -> LiveRunSnapshot {
        let elapsed: Int64
        switch stage {
        case .running:
            elapsed = activeAccumulatedMs + max(0, nowMs - activeSegmentStartClockMs)
        case .paused, .finished:
            elapsed = activeAccumulatedMs
        case .countdown:
            elapsed = 0
        }
        return LiveRunSnapshot(
            stage: stage,
            distanceM: distanceM,
            activeElapsedMs: elapsed,
            currentPaceSecPerKm: estimateCurrentPace(nowMs: nowMs),
            steps: steps,
            caloriesKcal: Int(((distanceM / 1000.0) * 62.0).rounded()),
            signalLevel: signalLevel,
            accuracyM: lastAccuracyM,
            currentPoint: lastRawDisplayPoint,
            pathSamples: points.map { TrackSample(longitude: $0.lonGcj, latitude: $0.latGcj, timeMs: $0.timeMs) }
        )
    }

    private func estimateCurrentPace(nowMs: Int64) -> Int? {
        guard points.count >= 2, let tail = points.last, nowMs - tail.timeMs <= 12_000 else {
            return nil
        }
        var dist = 0.0
        var anchor = tail
        for i in stride(from: points.count - 2, through: 0, by: -1) {
            let prev = points[i]
            if prev.segmentIndex != tail.segmentIndex { break }
            dist += GpsUtil.haversineDistance(
                lat1: prev.latGcj, lon1: prev.lonGcj,
                lat2: anchor.latGcj, lon2: anchor.lonGcj
            )
            anchor = prev
            if dist >= 25.0 || tail.timeMs - prev.timeMs >= 15_000 { break }
        }
        let dtSec = Double(tail.timeMs - anchor.timeMs) / 1000.0
        guard dist >= 6.0, dtSec > 0.5 else { return nil }
        let pace = Int((dtSec * 1000.0 / dist).rounded())
        return min(max(pace, 90), 1800)
    }

    static func evaluateRuleIssues(
        distanceM: Double,
        avgPaceSecPerKm: Int,
        pointCount: Int,
        maxJumpM: Double
    ) -> [String] {
        var issues: [String] = []
        if pointCount < 2 {
            issues.append("定位采样点不足 2 个，无法构成有效轨迹")
        }
        if distanceM < AppConfig.minDistanceKm * 1000.0 {
            issues.append(
                String(format: "有效距离 %.2f km，不足学校最低 %.2f km 要求", distanceM / 1000.0, AppConfig.minDistanceKm)
            )
        }
        if avgPaceSecPerKm <= 0 || avgPaceSecPerKm < AppConfig.minPaceSec || avgPaceSecPerKm > AppConfig.maxPaceSec {
            issues.append("平均配速不在学校要求的 3'00\"–9'00\"/km 区间内")
        }
        if maxJumpM > DataGenerator.jumpThresholdM {
            issues.append(String(format: "存在 %.0f m GPS 跳段（超过 150 m 阈值）", maxJumpM))
        }
        return issues
    }
}
