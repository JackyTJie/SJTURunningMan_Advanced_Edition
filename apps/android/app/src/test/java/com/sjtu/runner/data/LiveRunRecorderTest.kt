package com.sjtu.runner.data

import com.sjtu.runner.network.PointRules
import com.sjtu.runner.utils.GpsUtil
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveRunRecorderTest {

    @Test
    fun coordinateRoundTripAndWgs84ToGcj02OffsetAreAccurate() {
        val wgsLon = 121.436
        val wgsLat = 31.025
        val (gcjLon, gcjLat) = GpsUtil.wgs84ToGcj02(wgsLon, wgsLat)
        assertTrue("GCJ02 offset should apply inside China", gcjLon > wgsLon && gcjLat < wgsLat)

        val (bdLon, bdLat) = GpsUtil.gcj02ToBd09(gcjLon, gcjLat)
        val restored = DataGenerator.correct(listOf(bdLon to bdLat)).first()
        val driftM = GpsUtil.haversineDistance(gcjLat, gcjLon, restored.second, restored.first)
        assertTrue("BD09 round-trip drift should be < 2m, got $driftM", driftM < 2.0)
    }

    @Test
    fun recorderFiltersSpikesHandlesPauseAndBuildsCompliantPayload() {
        val recorder = LiveRunRecorder()
        val t0 = 1_700_000_000_000L
        recorder.beginRunning(t0)

        // ~1.35 km straight run along campus at ~3.1 m/s (approx 5'22"/km)
        var lat = 31.0250
        val lon = 121.4360
        for (sec in 0..438 step 3) {
            if (sec == 150) {
                // Inject a wild GPS teleport spike (>50 m/s) that should be rejected
                recorder.onLocation(lon + 0.02, lat + 0.02, 8f, t0 + sec * 1000L)
                continue
            }
            lat += 0.000084 // ~9.3m per 3s -> ~3.1 m/s
            recorder.onLocation(lon, lat, 6f, t0 + sec * 1000L)
        }

        // Pause for 60s without affecting active elapsed time
        val paused = recorder.pause(t0 + 443_000L)
        assertEquals(443_000L, paused.activeElapsedMs)
        recorder.resume(t0 + 503_000L)
        recorder.onLocation(lon, lat + 0.000084, 5f, t0 + 506_000L)

        val summary = recorder.finish(t0 + 508_000L)
        assertTrue("Distance should exceed 1.2km, got ${summary.distanceM}", summary.distanceM >= 1200.0)
        assertTrue("Distance should stay under 1.6km after spike filter, got ${summary.distanceM}", summary.distanceM < 1600.0)
        assertTrue("Run should be rule compliant: ${summary.ruleIssues}", summary.isRuleCompliant)
        assertTrue(summary.canUpload)
        assertTrue(summary.canSaveRoute)

        val payload = summary.buildUploadPayload("test-uid", PointRules(id = 6, spmin = 180, spmax = 540))
        assertEquals(1, payload.size)
        val item = payload.first()
        assertEquals(9, item["id"])
        assertEquals("test-uid", item["userId"])
        @Suppress("UNCHECKED_CAST")
        val tracks = item["tracks"] as List<Map<String, Any>>
        assertTrue("Pause/resume should create segmented tracks", tracks.size >= 2)
        assertEquals("stop", tracks.last()["status"])
        assertEquals(1, tracks.last()["counts"])
    }

    @Test
    fun shortRunFlagsRuleIssueButAllowsUserControlledUploadOrSave() {
        val recorder = LiveRunRecorder()
        val t0 = 1_700_000_000_000L
        recorder.beginRunning(t0)
        recorder.onLocation(121.4360, 31.0250, 8f, t0)
        recorder.onLocation(121.4360, 31.0260, 8f, t0 + 35_000L)
        val summary = recorder.finish(t0 + 36_000L)
        assertFalse(summary.isRuleCompliant)
        assertTrue(summary.ruleIssues.any { it.contains("1.20 km") })
        assertTrue(summary.canUpload)
        assertTrue(summary.canSaveRoute)
    }
}
