package com.sjtu.runner.utils

import android.content.Context
import java.io.File
import kotlin.math.*

object GpsUtil {
    const val EARTH_RADIUS = 6371000.0
    private const val X_PI = PI * 3000.0 / 180.0
    private const val KRASOVSKY_A = 6378245.0
    private const val KRASOVSKY_EE = 0.00669342162296594323

    fun haversineDistance(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val dLat = Math.toRadians(lat2 - lat1)
        val dLon = Math.toRadians(lon2 - lon1)
        val a = sin(dLat / 2).pow(2) +
                cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) *
                sin(dLon / 2).pow(2)
        val c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return EARTH_RADIUS * c
    }

    private fun outOfChina(lon: Double, lat: Double): Boolean =
        !(lon in 72.004..137.8347 && lat in 0.8293..55.8271)

    private fun transformLat(x: Double, y: Double): Double {
        var r = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        r += (20.0 * sin(6.0 * x * PI) + 20.0 * sin(2.0 * x * PI)) * 2.0 / 3.0
        r += (20.0 * sin(y * PI) + 40.0 * sin(y / 3.0 * PI)) * 2.0 / 3.0
        r += (160.0 * sin(y / 12.0 * PI) + 320.0 * sin(y * PI / 30.0)) * 2.0 / 3.0
        return r
    }

    private fun transformLon(x: Double, y: Double): Double {
        var r = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        r += (20.0 * sin(6.0 * x * PI) + 20.0 * sin(2.0 * x * PI)) * 2.0 / 3.0
        r += (20.0 * sin(x * PI) + 40.0 * sin(x / 3.0 * PI)) * 2.0 / 3.0
        r += (150.0 * sin(x / 12.0 * PI) + 300.0 * sin(x / 30.0 * PI)) * 2.0 / 3.0
        return r
    }

    /** 将系统 GPS 返回的 WGS84 坐标转为国内地图与交大打卡接口使用的 GCJ02 坐标。 */
    fun wgs84ToGcj02(lon: Double, lat: Double): Pair<Double, Double> {
        if (outOfChina(lon, lat)) return lon to lat
        var dLat = transformLat(lon - 105.0, lat - 35.0)
        var dLon = transformLon(lon - 105.0, lat - 35.0)
        val radLat = lat / 180.0 * PI
        val magic = 1.0 - KRASOVSKY_EE * sin(radLat).pow(2)
        val sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((KRASOVSKY_A * (1.0 - KRASOVSKY_EE)) / (magic * sqrtMagic) * PI)
        dLon = (dLon * 180.0) / (KRASOVSKY_A / sqrtMagic * cos(radLat) * PI)
        return (lon + dLon) to (lat + dLat)
    }

    /** 将 GCJ02 坐标转为项目路线文件使用的 BD09 坐标（与 DataGenerator.correct 互逆）。 */
    fun gcj02ToBd09(lon: Double, lat: Double): Pair<Double, Double> {
        val z = hypot(lon, lat) + 0.00002 * sin(lat * X_PI)
        val theta = atan2(lat, lon) + 0.000003 * cos(lon * X_PI)
        return (z * cos(theta) + 0.0065) to (z * sin(theta) + 0.006)
    }

    fun readCoordinates(context: Context): List<Pair<Double, Double>> {
        val list = mutableListOf<Pair<Double, Double>>()
        context.resources.openRawResource(
            context.resources.getIdentifier("route_coordinates", "raw", context.packageName)
        ).bufferedReader().use { reader ->
            reader.lineSequence().forEach { line ->
                val parts = line.trim().split(",")
                if (parts.size == 2) {
                    list.add(parts[0].toDouble() to parts[1].toDouble())
                }
            }
        }
        return list
    }

    // 新增：从文件读取坐标
    fun readCoordinatesFromFile(file: File): List<Pair<Double, Double>> {
        val list = mutableListOf<Pair<Double, Double>>()
        if (!file.exists()) return list
        file.bufferedReader().use { reader ->
            reader.lineSequence().forEach { line ->
                val parts = line.trim().split(",")
                if (parts.size == 2) {
                    list.add(parts[0].toDouble() to parts[1].toDouble())
                }
            }
        }
        return list
    }
}