package com.sjtu.runner.data

import com.sjtu.runner.config.AppConfig
import com.sjtu.runner.network.PointRules
import com.sjtu.runner.utils.GpsUtil
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

enum class LiveRunStage {
    COUNTDOWN,
    RUNNING,
    PAUSED,
    FINISHED
}

enum class GpsSignalLevel(val label: String) {
    SEARCHING("GPS 搜索中"),
    STRONG("GPS 强"),
    MEDIUM("GPS 中"),
    WEAK("GPS 弱")
}

data class RecordedPoint(
    val lonGcj: Double,
    val latGcj: Double,
    val timeMs: Long,
    val step: Int,
    val segmentIndex: Int
)

data class RecordedRunSummary(
    val startedAtMs: Long,
    val endedAtMs: Long,
    val distanceM: Double,
    val durationSec: Int,
    val avgPaceSecPerKm: Int,
    val steps: Int,
    val caloriesKcal: Int,
    val points: List<RecordedPoint>,
    val maxJumpM: Double,
    val defaultRouteName: String,
    val ruleIssues: List<String>
) {
    val isRuleCompliant: Boolean get() = ruleIssues.isEmpty()
    val canUpload: Boolean get() = points.size >= 2 && distanceM >= 10.0
    val canSaveRoute: Boolean get() = points.size >= 2 && distanceM >= 1.0

    fun toTrackSamples(): List<TrackSample> =
        points.map { TrackSample(it.lonGcj, it.latGcj, it.timeMs) }

    fun toBd09RouteCoordinates(): List<LngLat> =
        points.map { GpsUtil.gcj02ToBd09(it.lonGcj, it.latGcj) }

    fun buildUploadPayload(userId: String, rules: PointRules = PointRules(9, 180, 540)): List<Map<String, Any>> {
        val grouped = points.groupBy { it.segmentIndex }.toSortedMap()
        val tracks = mutableListOf<Map<String, Any>>()
        var prevSegLast: RecordedPoint? = null
        for ((_, rawSegPoints) in grouped) {
            if (rawSegPoints.isEmpty()) continue
            val segPoints = if (prevSegLast != null) {
                val dt = rawSegPoints.first().timeMs - prevSegLast.timeMs
                val gap = GpsUtil.haversineDistance(
                    prevSegLast.latGcj, prevSegLast.lonGcj,
                    rawSegPoints.first().latGcj, rawSegPoints.first().lonGcj
                )
                if (dt in 0..15_000L && gap < 150.0) {
                    listOf(prevSegLast) + rawSegPoints
                } else {
                    rawSegPoints
                }
            } else {
                rawSegPoints
            }
            var segDist = 0.0
            for (i in 1 until segPoints.size) {
                segDist += GpsUtil.haversineDistance(
                    segPoints[i - 1].latGcj, segPoints[i - 1].lonGcj,
                    segPoints[i].latGcj, segPoints[i].lonGcj
                )
            }
            val segDuration = max(
                1,
                ((segPoints.last().timeMs - segPoints.first().timeMs) / 1000L).toInt()
            )
            val segPace = if (segDist >= 1.0) segDuration * 1000.0 / segDist else 0.0
            val state = when {
                segDist < 1.0 || segPace > rules.spmax -> 1
                segPace < rules.spmin -> 2
                else -> 0
            }
            val pointMaps = segPoints.map { pt ->
                mapOf(
                    "latLng" to mapOf("latitude" to pt.latGcj, "longitude" to pt.lonGcj),
                    "location" to "${fmtCoord(pt.lonGcj)},${fmtCoord(pt.latGcj)}",
                    "locatetime" to pt.timeMs,
                    "step" to pt.step
                )
            }
            tracks.add(
                mapOf(
                    "counts" to segPoints.size,
                    "distance" to (0.01 + segDist),
                    "duration" to segDuration,
                    "points" to pointMaps,
                    "status" to if (state == 0) "normal" else "invalid",
                    "trid" to UUID.randomUUID().toString(),
                    "tstate" to state
                )
            )
            prevSegLast = rawSegPoints.last()
        }
        points.lastOrNull()?.let { lastPt ->
            tracks.add(
                mapOf(
                    "counts" to 1,
                    "distance" to 0.01,
                    "duration" to 0,
                    "points" to listOf(
                        mapOf(
                            "latLng" to mapOf("latitude" to lastPt.latGcj, "longitude" to lastPt.lonGcj),
                            "location" to "${fmtCoord(lastPt.lonGcj)},${fmtCoord(lastPt.latGcj)}",
                            "locatetime" to lastPt.timeMs,
                            "step" to lastPt.step
                        )
                    ),
                    "status" to "stop",
                    "trid" to UUID.randomUUID().toString(),
                    "tstate" to 0
                )
            )
        }
        val runId = if (rules.id == 6) 9 else rules.id
        return listOf(
            mapOf(
                "fravg" to 0,
                "id" to runId,
                "sid" to UUID.randomUUID().toString(),
                "signpoints" to emptyList<Any>(),
                "spavg" to avgPaceSecPerKm,
                "state" to "0",
                "tracks" to tracks,
                "userId" to userId
            )
        )
    }

    private fun fmtCoord(v: Double): String =
        String.format(Locale.ROOT, "%.7f", v).trimEnd('0').trimEnd('.')
}

data class LiveRunSnapshot(
    val stage: LiveRunStage = LiveRunStage.COUNTDOWN,
    val distanceM: Double = 0.0,
    val activeElapsedMs: Long = 0L,
    val currentPaceSecPerKm: Int? = null,
    val steps: Int = 0,
    val caloriesKcal: Int = 0,
    val signalLevel: GpsSignalLevel = GpsSignalLevel.SEARCHING,
    val accuracyM: Float? = null,
    val currentPoint: TrackSample? = null,
    val pathSamples: List<TrackSample> = emptyList()
)

/**
 * 实时定位跑步轨迹采集器：负责 WGS84->GCJ02 转换、飘点过滤、暂停分段、步数与实时配速估算。
 */
class LiveRunRecorder {
    private var stage = LiveRunStage.COUNTDOWN
    private var startedAtMs: Long = 0L
    private var activeAccumulatedMs: Long = 0L
    private var activeSegmentStartClockMs: Long = 0L
    private var distanceM: Double = 0.0
    private var steps: Int = 0
    private var segmentIndex: Int = 0
    private var breakSegmentOnNextPoint = false

    private var lastRawDisplayPoint: TrackSample? = null
    private var lastRecordedPoint: RecordedPoint? = null
    private var lastAccuracyM: Float? = null
    private var signalLevel = GpsSignalLevel.SEARCHING
    private val points = mutableListOf<RecordedPoint>()

    fun beginRunning(nowMs: Long = System.currentTimeMillis()): LiveRunSnapshot {
        stage = LiveRunStage.RUNNING
        if (startedAtMs == 0L) startedAtMs = nowMs
        activeSegmentStartClockMs = nowMs
        lastRawDisplayPoint?.let { displayPt ->
            if (points.isEmpty()) {
                val first = RecordedPoint(displayPt.longitude, displayPt.latitude, nowMs, 0, segmentIndex)
                points.add(first)
                lastRecordedPoint = first
            }
        }
        return snapshot(nowMs)
    }

    fun pause(nowMs: Long = System.currentTimeMillis()): LiveRunSnapshot {
        if (stage == LiveRunStage.RUNNING) {
            activeAccumulatedMs += max(0L, nowMs - activeSegmentStartClockMs)
            stage = LiveRunStage.PAUSED
            breakSegmentOnNextPoint = true
        }
        return snapshot(nowMs)
    }

    fun resume(nowMs: Long = System.currentTimeMillis()): LiveRunSnapshot {
        if (stage == LiveRunStage.PAUSED) {
            stage = LiveRunStage.RUNNING
            activeSegmentStartClockMs = nowMs
            breakSegmentOnNextPoint = true
        }
        return snapshot(nowMs)
    }

    fun onLocation(
        lonWgs84: Double,
        latWgs84: Double,
        accuracyM: Float?,
        timestampMs: Long = System.currentTimeMillis()
    ): LiveRunSnapshot {
        if (!lonWgs84.isFinite() || !latWgs84.isFinite() ||
            abs(lonWgs84) > 180.0 || abs(latWgs84) > 85.0
        ) {
            return snapshot(timestampMs)
        }
        lastAccuracyM = accuracyM?.takeIf { it.isFinite() && it >= 0f }
        signalLevel = when {
            lastAccuracyM == null -> GpsSignalLevel.MEDIUM
            lastAccuracyM!! <= 15f -> GpsSignalLevel.STRONG
            lastAccuracyM!! <= 35f -> GpsSignalLevel.MEDIUM
            else -> GpsSignalLevel.WEAK
        }

        val (lonGcj, latGcj) = GpsUtil.wgs84ToGcj02(lonWgs84, latWgs84)
        lastRawDisplayPoint = TrackSample(lonGcj, latGcj, timestampMs)

        if (stage != LiveRunStage.RUNNING) {
            return snapshot(timestampMs)
        }

        // 已有起点时丢弃精度极差的粗定位漂移点，避免虚增距离。
        if (points.isNotEmpty() && lastAccuracyM != null && lastAccuracyM!! > 50f) {
            return snapshot(timestampMs)
        }

        val prev = lastRecordedPoint
        if (prev == null) {
            val first = RecordedPoint(lonGcj, latGcj, timestampMs, steps, segmentIndex)
            points.add(first)
            lastRecordedPoint = first
            return snapshot(timestampMs)
        }

        if (breakSegmentOnNextPoint) {
            breakSegmentOnNextPoint = false
            val resumeJump = GpsUtil.haversineDistance(prev.latGcj, prev.lonGcj, latGcj, lonGcj)
            if (resumeJump > 20.0 || points.count { it.segmentIndex == segmentIndex } >= 2) {
                segmentIndex += 1
            }
            val resumed = RecordedPoint(lonGcj, latGcj, timestampMs, steps, segmentIndex)
            points.add(resumed)
            lastRecordedPoint = resumed
            return snapshot(timestampMs)
        }

        val dtMs = timestampMs - prev.timeMs
        val segDist = GpsUtil.haversineDistance(prev.latGcj, prev.lonGcj, latGcj, lonGcj)
        if (dtMs < 900L && segDist < 2.0) {
            return snapshot(timestampMs)
        }
        val dtSec = max(0.5, dtMs / 1000.0)
        val speedMps = segDist / dtSec
        // 明显超出人类跑步极限且瞬移的 GPS 飘点直接丢弃。
        if (speedMps > 12.0 && segDist > 80.0) {
            return snapshot(timestampMs)
        }
        // 原地静止抖动不重复记距离；超过 3 秒保留一个心跳点保证时长连续。
        if (segDist < 1.2) {
            if (dtMs >= 3000L) {
                val stay = RecordedPoint(lonGcj, latGcj, timestampMs, steps, segmentIndex)
                points.add(stay)
                lastRecordedPoint = stay
            }
            return snapshot(timestampMs)
        }

        distanceM += segDist
        val strideM = when {
            speedMps >= 3.8 -> 1.08
            speedMps >= 2.8 -> 0.96
            speedMps >= 1.8 -> 0.85
            else -> 0.72
        }
        steps += max(1, (segDist / strideM).roundToInt())
        if (points.count { it.segmentIndex == segmentIndex } >= 180) {
            segmentIndex += 1
        }
        val next = RecordedPoint(lonGcj, latGcj, timestampMs, steps, segmentIndex)
        points.add(next)
        lastRecordedPoint = next
        return snapshot(timestampMs)
    }

    fun finish(nowMs: Long = System.currentTimeMillis()): RecordedRunSummary {
        if (stage == LiveRunStage.RUNNING) {
            activeAccumulatedMs += max(0L, nowMs - activeSegmentStartClockMs)
        }
        stage = LiveRunStage.FINISHED
        val endMs = if (startedAtMs > 0L) nowMs else System.currentTimeMillis()
        val startMs = if (startedAtMs > 0L) startedAtMs else endMs
        val durationSec = max(0, (activeAccumulatedMs / 1000L).toInt())
        val avgPace = if (distanceM >= 10.0 && durationSec > 0) {
            (durationSec * 1000.0 / distanceM).roundToInt()
        } else {
            0
        }
        var maxJump = 0.0
        for (i in 1 until points.size) {
            if (points[i].segmentIndex != points[i - 1].segmentIndex) continue
            val d = GpsUtil.haversineDistance(
                points[i - 1].latGcj, points[i - 1].lonGcj,
                points[i].latGcj, points[i].lonGcj
            )
            if (d > maxJump) maxJump = d
        }
        val issues = evaluateRuleIssues(
            distanceM = distanceM,
            avgPaceSecPerKm = avgPace,
            pointCount = points.size,
            maxJumpM = maxJump
        )
        val formatter = SimpleDateFormat("MM-dd HH:mm", Locale.getDefault())
        val defaultName = "自由跑 ${formatter.format(Date(startMs))}"
        return RecordedRunSummary(
            startedAtMs = startMs,
            endedAtMs = endMs,
            distanceM = distanceM,
            durationSec = durationSec,
            avgPaceSecPerKm = avgPace,
            steps = steps,
            caloriesKcal = ((distanceM / 1000.0) * 62.0).roundToInt(),
            points = points.toList(),
            maxJumpM = maxJump,
            defaultRouteName = defaultName,
            ruleIssues = issues
        )
    }

    fun snapshot(nowMs: Long = System.currentTimeMillis()): LiveRunSnapshot {
        val elapsed = when (stage) {
            LiveRunStage.RUNNING -> activeAccumulatedMs + max(0L, nowMs - activeSegmentStartClockMs)
            LiveRunStage.PAUSED, LiveRunStage.FINISHED -> activeAccumulatedMs
            LiveRunStage.COUNTDOWN -> 0L
        }
        return LiveRunSnapshot(
            stage = stage,
            distanceM = distanceM,
            activeElapsedMs = elapsed,
            currentPaceSecPerKm = estimateCurrentPace(nowMs),
            steps = steps,
            caloriesKcal = ((distanceM / 1000.0) * 62.0).roundToInt(),
            signalLevel = signalLevel,
            accuracyM = lastAccuracyM,
            currentPoint = lastRawDisplayPoint,
            pathSamples = points.map { TrackSample(it.lonGcj, it.latGcj, it.timeMs) }
        )
    }

    private fun estimateCurrentPace(nowMs: Long): Int? {
        if (points.size < 2) return null
        val tail = points.last()
        if (nowMs - tail.timeMs > 12_000L) return null
        var dist = 0.0
        var anchor = tail
        for (i in points.lastIndex - 1 downTo 0) {
            val prev = points[i]
            if (prev.segmentIndex != tail.segmentIndex) break
            dist += GpsUtil.haversineDistance(prev.latGcj, prev.lonGcj, anchor.latGcj, anchor.lonGcj)
            anchor = prev
            if (dist >= 25.0 || tail.timeMs - prev.timeMs >= 15_000L) break
        }
        val dtSec = (tail.timeMs - anchor.timeMs) / 1000.0
        if (dist < 6.0 || dtSec <= 0.5) return null
        val pace = (dtSec * 1000.0 / dist).roundToInt()
        return pace.coerceIn(90, 1800)
    }

    companion object {
        fun evaluateRuleIssues(
            distanceM: Double,
            avgPaceSecPerKm: Int,
            pointCount: Int,
            maxJumpM: Double
        ): List<String> {
            val issues = mutableListOf<String>()
            if (pointCount < 2) {
                issues.add("定位采样点不足 2 个，无法构成有效轨迹")
            }
            if (distanceM < AppConfig.MIN_DISTANCE_KM * 1000.0) {
                issues.add(
                    String.format(
                        Locale.ROOT,
                        "有效距离 %.2f km，不足学校最低 %.2f km 要求",
                        distanceM / 1000.0,
                        AppConfig.MIN_DISTANCE_KM
                    )
                )
            }
            if (avgPaceSecPerKm <= 0 || avgPaceSecPerKm < AppConfig.MIN_PACE_SEC || avgPaceSecPerKm > AppConfig.MAX_PACE_SEC) {
                issues.add("平均配速不在学校要求的 3'00\"–9'00\"/km 区间内")
            }
            if (maxJumpM > DataGenerator.JUMP_THRESHOLD_M) {
                issues.add(
                    String.format(Locale.ROOT, "存在 %.0f m GPS 跳段（超过 150 m 阈值）", maxJumpM)
                )
            }
            return issues
        }
    }
}
