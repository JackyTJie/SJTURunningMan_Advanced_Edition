package com.sjtu.runner.route

import android.content.Context
import com.google.gson.Gson
import com.google.gson.reflect.TypeToken
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID

class RouteManager(private val context: Context) {

    companion object {
        private const val PREF_NAME = "route_prefs"
        private const val KEY_ROUTES = "custom_routes"
        private const val DEFAULT_ROUTE_ID = "default"
        private const val DEFAULT_ROUTE_NAME = "思源湖路线"
        private const val SOUTH_STADIUM_ROUTE_ID = "south_stadium"
        private const val SOUTH_STADIUM_ROUTE_NAME = "南区体育场路线"
        private const val ROUTES_DIR = "routes"
    }

    private val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
    private val gson = Gson()
    private val routesDir = File(context.filesDir, ROUTES_DIR).apply {
        if (!exists()) mkdirs()
    }

    fun getDefaultRoute(): RouteInfo {
        return RouteInfo(
            id = DEFAULT_ROUTE_ID,
            name = DEFAULT_ROUTE_NAME,
            filePath = "",
            isDefault = true,
            pointCount = getRawRoutePointCount("route_coordinates")
        )
    }

    fun getSouthStadiumRoute(): RouteInfo {
        return RouteInfo(
            id = SOUTH_STADIUM_ROUTE_ID,
            name = SOUTH_STADIUM_ROUTE_NAME,
            filePath = "",
            isDefault = true,
            pointCount = getRawRoutePointCount("south_stadium")
        )
    }

    suspend fun getCustomRoutes(): List<RouteInfo> = withContext(Dispatchers.IO) {
        val json = prefs.getString(KEY_ROUTES, "[]")
        val type = object : TypeToken<List<RouteInfo>>() {}.type
        val routes: List<RouteInfo> = gson.fromJson(json, type)
        routes.map { route ->
            route.copy(pointCount = getRoutePointCount(route))
        }
    }

    suspend fun getAllRoutes(): List<RouteInfo> = withContext(Dispatchers.IO) {
        val customRoutes = getCustomRoutes()
        listOf(getDefaultRoute(), getSouthStadiumRoute()) + customRoutes
    }

    suspend fun saveCustomRoute(name: String, coordinates: List<Pair<Double, Double>>): RouteInfo? = withContext(Dispatchers.IO) {
        if (name.isBlank() || coordinates.isEmpty()) return@withContext null

        val routeId = UUID.randomUUID().toString()
        val routeFile = File(routesDir, "$routeId.txt")

        val success = routeFile.writeCoordinates(coordinates)
        if (!success) return@withContext null

        val newRoute = RouteInfo(
            id = routeId,
            name = name,
            filePath = routeFile.absolutePath,
            isDefault = false,
            pointCount = coordinates.size
        )

        val currentRoutes = getCustomRoutes().toMutableList()
        currentRoutes.add(newRoute)
        saveRouteList(currentRoutes)

        return@withContext newRoute
    }

    suspend fun deleteRoute(routeId: String): Boolean = withContext(Dispatchers.IO) {
        val currentRoutes = getCustomRoutes().toMutableList()
        val routeToDelete = currentRoutes.find { it.id == routeId } ?: return@withContext false

        val file = File(routeToDelete.filePath)
        if (file.exists() && file.canonicalFile.parentFile == routesDir.canonicalFile) {
            file.delete()
        }

        currentRoutes.remove(routeToDelete)
        saveRouteList(currentRoutes)

        return@withContext true
    }

    suspend fun getRouteCoordinates(route: RouteInfo): List<Pair<Double, Double>> = withContext(Dispatchers.IO) {
        if (route.id == SOUTH_STADIUM_ROUTE_ID) {
            return@withContext readRawRouteCoordinates("south_stadium")
        }
        if (route.isDefault) {
            return@withContext readRawRouteCoordinates("route_coordinates")
        }
        val file = File(route.filePath)
        if (!file.exists()) return@withContext emptyList()
        file.readCoordinates()
    }

    private fun getRoutePointCount(route: RouteInfo): Int {
        if (route.id == SOUTH_STADIUM_ROUTE_ID) return getRawRoutePointCount("south_stadium")
        if (route.isDefault) return getRawRoutePointCount("route_coordinates")
        val file = File(route.filePath)
        if (!file.exists()) return 0
        return file.useLines { it.count() }
    }

    private fun getRawRoutePointCount(rawName: String): Int {
        return try {
            context.resources.openRawResource(
                context.resources.getIdentifier(rawName, "raw", context.packageName)
            ).bufferedReader().useLines { it.count() }
        } catch (e: Exception) {
            0
        }
    }

    private suspend fun readRawRouteCoordinates(rawName: String): List<Pair<Double, Double>> = withContext(Dispatchers.IO) {
        val list = mutableListOf<Pair<Double, Double>>()
        try {
            context.resources.openRawResource(
                context.resources.getIdentifier(rawName, "raw", context.packageName)
            ).bufferedReader().use { reader ->
                reader.lineSequence().forEach { line ->
                    val parts = line.trim().split(",")
                    if (parts.size == 2) {
                        list.add(parts[0].toDouble() to parts[1].toDouble())
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
        list
    }

    private fun saveRouteList(routes: List<RouteInfo>) {
        val json = gson.toJson(routes)
        prefs.edit().putString(KEY_ROUTES, json).apply()
    }

    // 扩展函数：写入坐标到文件
    private fun File.writeCoordinates(coordinates: List<Pair<Double, Double>>): Boolean {
        return try {
            writeText(buildString {
                coordinates.forEach { (lng, lat) ->
                    appendLine("$lng,$lat")
                }
            })
            true
        } catch (e: Exception) {
            false
        }
    }

    // 扩展函数：从文件读取坐标
    private fun File.readCoordinates(): List<Pair<Double, Double>> {
        val list = mutableListOf<Pair<Double, Double>>()
        forEachLine { line ->
            val parts = line.trim().split(",")
            if (parts.size == 2) {
                list.add(parts[0].toDouble() to parts[1].toDouble())
            }
        }
        return list
    }
}