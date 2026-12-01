package com.sjtu.runner.ui

import android.Manifest
import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Bundle
import android.os.Looper
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.CloudUpload
import androidx.compose.material.icons.filled.GpsFixed
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.outlined.BookmarkAdd
import androidx.compose.material.icons.outlined.MyLocation
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.sjtu.runner.config.AppConfig
import com.sjtu.runner.data.GpsSignalLevel
import com.sjtu.runner.data.LiveRunRecorder
import com.sjtu.runner.data.LiveRunSnapshot
import com.sjtu.runner.data.LiveRunStage
import com.sjtu.runner.data.RecordedRunSummary
import com.sjtu.runner.ui.components.RoutePreviewCanvas
import com.sjtu.runner.ui.components.formatPaceSec
import com.sjtu.runner.ui.theme.LocalAppColors
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale

private val SJTU_RUN_GREEN = Color(0xFF10B981)
private val SJTU_RUN_BLUE = Color(0xFF0B6BA5)
private val SJTU_RUN_DARK = Color(0xFF0A2239)

private fun hasLocationPermission(context: android.content.Context): Boolean {
    val fine = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
        PackageManager.PERMISSION_GRANTED
    val coarse = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) ==
        PackageManager.PERMISSION_GRANTED
    return fine || coarse
}

private fun formatElapsedClock(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    val h = totalSec / 3600L
    val m = (totalSec % 3600L) / 60L
    val s = totalSec % 60L
    return if (h > 0L) {
        String.format(Locale.ROOT, "%02d:%02d:%02d", h, m, s)
    } else {
        String.format(Locale.ROOT, "%02d:%02d", m, s)
    }
}

@Composable
fun GoRunScreen(
    summary: RecordedRunSummary?,
    loggedIn: Boolean,
    uploading: Boolean,
    uploaded: Boolean,
    savedRouteName: String?,
    onFinishRun: (RecordedRunSummary) -> Unit,
    onSaveRoute: (String) -> Unit,
    onUploadRun: () -> Unit,
    onRequestLogin: () -> Unit,
    onExit: () -> Unit
) {
    val context = LocalContext.current
    val view = LocalView.current

    var permissionGranted by remember { mutableStateOf(hasLocationPermission(context)) }
    var permissionRequestedOnce by remember { mutableStateOf(false) }

    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions()
    ) { result ->
        permissionGranted = result[Manifest.permission.ACCESS_FINE_LOCATION] == true ||
            result[Manifest.permission.ACCESS_COARSE_LOCATION] == true
        permissionRequestedOnce = true
    }

    LaunchedEffect(Unit) {
        if (!permissionGranted && !permissionRequestedOnce && summary == null) {
            permissionRequestedOnce = true
            permissionLauncher.launch(
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                )
            )
        }
    }

    // 跑步过程中保持屏幕常亮，退出或结算后自动恢复。
    DisposableEffect(summary) {
        view.keepScreenOn = summary == null
        onDispose {
            view.keepScreenOn = false
        }
    }

    Surface(
        modifier = Modifier.fillMaxSize(),
        color = MaterialTheme.colorScheme.background,
        contentColor = MaterialTheme.colorScheme.onBackground
    ) {
        if (summary != null) {
            GoRunSummaryView(
                summary = summary,
                loggedIn = loggedIn,
                uploading = uploading,
                uploaded = uploaded,
                savedRouteName = savedRouteName,
                onSaveRoute = onSaveRoute,
                onUploadRun = onUploadRun,
                onRequestLogin = onRequestLogin,
                onExit = onExit
            )
        } else if (!permissionGranted) {
            GoRunPermissionView(
                onRetry = {
                    permissionLauncher.launch(
                        arrayOf(
                            Manifest.permission.ACCESS_FINE_LOCATION,
                            Manifest.permission.ACCESS_COARSE_LOCATION
                        )
                    )
                },
                onOpenSettings = {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", context.packageName, null)
                    )
                    context.startActivity(intent)
                },
                onCancel = onExit
            )
        } else {
            GoRunActiveView(
                onFinishRun = onFinishRun,
                onCancelRun = onExit
            )
        }
    }
}

@Composable
private fun GoRunPermissionView(
    onRetry: () -> Unit,
    onOpenSettings: () -> Unit,
    onCancel: () -> Unit
) {
    BackHandler(onBack = onCancel)
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            shape = RoundedCornerShape(24.dp),
            color = LocalAppColors.current.card,
            contentColor = MaterialTheme.colorScheme.onSurface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            tonalElevation = 2.dp
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(64.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.GpsFixed,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(32.dp)
                    )
                }
                Text(
                    "需要定位权限才能开始去跑步",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onSurface
                )
                Text(
                    "遵循最小权限原则，应用仅在你主动使用「去跑步」功能时申请前台定位，用于实时计算里程、配速并绘制运动轨迹，不会在后台收集位置。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    OutlinedButton(
                        onClick = onCancel,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("暂不使用")
                    }
                    Button(
                        onClick = onRetry,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("授权定位")
                    }
                }
                TextButton(onClick = onOpenSettings) {
                    Text("若已永久拒绝，前往系统设置开启")
                }
            }
        }
    }
}

@SuppressLint("MissingPermission")
@Composable
private fun GoRunActiveView(
    onFinishRun: (RecordedRunSummary) -> Unit,
    onCancelRun: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val recorder = remember { LiveRunRecorder() }
    var snapshot by remember { mutableStateOf(recorder.snapshot()) }
    var countdown by remember { mutableIntStateOf(3) }
    var followCurrent by remember { mutableStateOf(true) }
    var showExitConfirm by remember { mutableStateOf(false) }
    var holdHint by remember { mutableStateOf<String?>(null) }

    BackHandler {
        if (snapshot.stage == LiveRunStage.COUNTDOWN) {
            onCancelRun()
        } else {
            showExitConfirm = true
        }
    }

    // 3-2-1 倒计时完成后自动进入跑步状态。
    LaunchedEffect(snapshot.stage) {
        if (snapshot.stage != LiveRunStage.COUNTDOWN) return@LaunchedEffect
        for (tick in 3 downTo 1) {
            countdown = tick
            delay(1000L)
            if (snapshot.stage != LiveRunStage.COUNTDOWN) return@LaunchedEffect
        }
        snapshot = recorder.beginRunning()
    }

    // 1 秒刷新计时与实时配速显示。
    LaunchedEffect(snapshot.stage) {
        while (snapshot.stage == LiveRunStage.RUNNING) {
            delay(1000L)
            snapshot = recorder.snapshot()
        }
    }

    // 按需注册系统前台定位监听（退出即反注册）。
    DisposableEffect(Unit) {
        val locationManager = context.getSystemService(android.content.Context.LOCATION_SERVICE) as LocationManager
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                snapshot = recorder.onLocation(
                    lonWgs84 = location.longitude,
                    latWgs84 = location.latitude,
                    accuracyM = if (location.hasAccuracy()) location.accuracy else null,
                    timestampMs = if (location.time > 0L) location.time else System.currentTimeMillis()
                )
            }

            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
        }

        val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        for (provider in providers) {
            runCatching {
                if (locationManager.isProviderEnabled(provider)) {
                    locationManager.getLastKnownLocation(provider)?.let { last ->
                        if (System.currentTimeMillis() - last.time <= 60_000L) {
                            snapshot = recorder.onLocation(
                                lonWgs84 = last.longitude,
                                latWgs84 = last.latitude,
                                accuracyM = if (last.hasAccuracy()) last.accuracy else null,
                                timestampMs = System.currentTimeMillis()
                            )
                        }
                    }
                    locationManager.requestLocationUpdates(
                        provider,
                        1000L,
                        1.0f,
                        listener,
                        Looper.getMainLooper()
                    )
                }
            }
        }

        onDispose {
            runCatching { locationManager.removeUpdates(listener) }
        }
    }

    Box(modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        Column(modifier = Modifier.fillMaxSize()) {
            // 上半屏：实时地图轨迹画布
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
            ) {
                RoutePreviewCanvas(
                    samples = snapshot.pathSamples,
                    currentPoint = snapshot.currentPoint,
                    followCurrent = followCurrent,
                    modifier = Modifier.fillMaxSize()
                )

                // 仿交我办顶部状态悬浮条：退出 + GPS 信号 + 规则胶囊 + 居中定位
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .statusBarsPadding()
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Surface(
                        shape = CircleShape,
                        color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.94f),
                        contentColor = MaterialTheme.colorScheme.onSurface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)),
                        shadowElevation = 4.dp
                    ) {
                        IconButton(
                            onClick = { showExitConfirm = true },
                            modifier = Modifier.size(40.dp)
                        ) {
                            Icon(
                                Icons.AutoMirrored.Filled.ArrowBack,
                                contentDescription = "退出去跑步",
                                tint = MaterialTheme.colorScheme.onSurface
                            )
                        }
                    }

                    GpsStatusPill(
                        signalLevel = snapshot.signalLevel,
                        accuracyM = snapshot.accuracyM
                    )

                    Spacer(modifier = Modifier.weight(1f))

                    Surface(
                        shape = RoundedCornerShape(20.dp),
                        color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.94f),
                        contentColor = MaterialTheme.colorScheme.onSurface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)),
                        shadowElevation = 4.dp
                    ) {
                        Text(
                            String.format(Locale.ROOT, "校园跑 ≥%.2fkm", AppConfig.MIN_DISTANCE_KM),
                            style = MaterialTheme.typography.labelMedium,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp)
                        )
                    }

                    Surface(
                        shape = CircleShape,
                        color = if (followCurrent) SJTU_RUN_BLUE else MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.94f),
                        contentColor = if (followCurrent) Color.White else MaterialTheme.colorScheme.onSurface,
                        border = if (followCurrent) null else BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)),
                        shadowElevation = 4.dp
                    ) {
                        IconButton(
                            onClick = { followCurrent = !followCurrent },
                            modifier = Modifier.size(40.dp)
                        ) {
                            Icon(
                                Icons.Outlined.MyLocation,
                                contentDescription = "跟随当前位置",
                                tint = if (followCurrent) Color.White else MaterialTheme.colorScheme.onSurface
                            )
                        }
                    }
                }
            }

            // 下半屏：仿交我办体育跑步数据仪表盘
            Surface(
                shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp),
                color = LocalAppColors.current.card,
                contentColor = MaterialTheme.colorScheme.onSurface,
                tonalElevation = 4.dp,
                shadowElevation = 10.dp
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .navigationBarsPadding()
                        .padding(horizontal = 22.dp, vertical = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    val km = snapshot.distanceM / 1000.0
                    val targetRatio = (km / AppConfig.MIN_DISTANCE_KM).toFloat().coerceIn(0f, 1f)
                    val animatedRatio by animateFloatAsState(targetValue = targetRatio, label = "distance_goal")
                    val goalReached = km >= AppConfig.MIN_DISTANCE_KM

                    Row(
                        verticalAlignment = Alignment.Bottom,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        Text(
                            text = String.format(Locale.ROOT, "%.2f", km),
                            fontSize = 52.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            color = MaterialTheme.colorScheme.onSurface
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(
                            text = "公里",
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(bottom = 10.dp)
                        )
                    }

                    Spacer(modifier = Modifier.height(6.dp))
                    LinearProgressIndicator(
                        progress = { animatedRatio },
                        modifier = Modifier
                            .fillMaxWidth(0.75f)
                            .height(6.dp)
                            .clip(RoundedCornerShape(999.dp)),
                        color = if (goalReached) SJTU_RUN_GREEN else MaterialTheme.colorScheme.primary,
                        trackColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.14f)
                    )
                    Spacer(modifier = Modifier.height(6.dp))
                    Text(
                        text = if (goalReached) {
                            String.format(Locale.ROOT, "已达到 %.2f km 达标距离", AppConfig.MIN_DISTANCE_KM)
                        } else {
                            String.format(
                                Locale.ROOT,
                                "距离 %.2f km 达标还差 %.2f km",
                                AppConfig.MIN_DISTANCE_KM,
                                (AppConfig.MIN_DISTANCE_KM - km).coerceAtLeast(0.0)
                            )
                        },
                        style = MaterialTheme.typography.labelMedium,
                        color = if (goalReached) SJTU_RUN_GREEN else MaterialTheme.colorScheme.onSurfaceVariant,
                        fontWeight = FontWeight.Medium
                    )

                    Spacer(modifier = Modifier.height(18.dp))

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceEvenly
                    ) {
                        SportMetricColumn(
                            label = "实时配速",
                            value = snapshot.currentPaceSecPerKm?.let { formatPaceSec(it) } ?: "--'--\""
                        )
                        SportMetricColumn(
                            label = "运动用时",
                            value = formatElapsedClock(snapshot.activeElapsedMs)
                        )
                        SportMetricColumn(
                            label = "步数 / 热量",
                            value = "${snapshot.steps} 步",
                            subValue = "${snapshot.caloriesKcal} kcal"
                        )
                    }

                    if (holdHint != null) {
                        Spacer(modifier = Modifier.height(10.dp))
                        Text(
                            text = holdHint!!,
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.error
                        )
                    }

                    Spacer(modifier = Modifier.height(22.dp))

                    if (snapshot.stage == LiveRunStage.RUNNING) {
                        CircleControlButton(
                            label = "暂停",
                            containerColor = SJTU_RUN_BLUE,
                            onClick = {
                                holdHint = null
                                snapshot = recorder.pause()
                            }
                        ) {
                            Icon(
                                Icons.Filled.Pause,
                                contentDescription = "暂停",
                                tint = Color.White,
                                modifier = Modifier.size(34.dp)
                            )
                        }
                    } else if (snapshot.stage == LiveRunStage.PAUSED) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(36.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            CircleControlButton(
                                label = "继续",
                                containerColor = SJTU_RUN_GREEN,
                                onClick = {
                                    holdHint = null
                                    snapshot = recorder.resume()
                                }
                            ) {
                                Icon(
                                    Icons.Filled.PlayArrow,
                                    contentDescription = "继续",
                                    tint = Color.White,
                                    modifier = Modifier.size(34.dp)
                                )
                            }

                            HoldToFinishButton(
                                onShortPress = { holdHint = "请长按 1.2 秒结束跑步" },
                                onFinished = {
                                    holdHint = null
                                    onFinishRun(recorder.finish())
                                },
                                scope = scope
                            )
                        }
                    }
                }
            }
        }

        // 3-2-1 倒计时遮罩
        if (snapshot.stage == LiveRunStage.COUNTDOWN) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            listOf(SJTU_RUN_DARK, SJTU_RUN_BLUE)
                        )
                    )
                    .statusBarsPadding()
                    .navigationBarsPadding(),
                contentAlignment = Alignment.Center
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(18.dp)
                ) {
                    Text(
                        "交我办 · 校园自由跑",
                        style = MaterialTheme.typography.titleMedium,
                        color = Color.White.copy(alpha = 0.85f)
                    )
                    Text(
                        text = "$countdown",
                        fontSize = 104.sp,
                        fontWeight = FontWeight.ExtraBold,
                        color = Color.White
                    )
                    Text(
                        text = "正在同步卫星定位 · ${snapshot.signalLevel.label}",
                        style = MaterialTheme.typography.bodyMedium,
                        color = Color.White.copy(alpha = 0.8f)
                    )
                    Spacer(modifier = Modifier.height(16.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        OutlinedButton(
                            onClick = onCancelRun,
                            border = BorderStroke(1.dp, Color.White.copy(alpha = 0.5f)),
                            colors = ButtonDefaults.outlinedButtonColors(contentColor = Color.White)
                        ) {
                            Text("取消")
                        }
                        FilledTonalButton(
                            onClick = { snapshot = recorder.beginRunning() }
                        ) {
                            Text("立即开始")
                        }
                    }
                }
            }
        }
    }

    if (showExitConfirm) {
        AlertDialog(
            onDismissRequest = { showExitConfirm = false },
            title = { Text("结束或放弃本次跑步？") },
            text = { Text("可以直接结算本次跑步（选择是否上传或保存路线），也可以直接放弃并返回工作台。") },
            confirmButton = {
                Button(
                    onClick = {
                        showExitConfirm = false
                        onFinishRun(recorder.finish())
                    }
                ) {
                    Text("结束并结算")
                }
            },
            dismissButton = {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    TextButton(
                        onClick = {
                            showExitConfirm = false
                            onCancelRun()
                        }
                    ) {
                        Text("放弃返回", color = MaterialTheme.colorScheme.error)
                    }
                    TextButton(onClick = { showExitConfirm = false }) {
                        Text("继续跑")
                    }
                }
            }
        )
    }
}

@Composable
private fun GpsStatusPill(
    signalLevel: GpsSignalLevel,
    accuracyM: Float?
) {
    val dotColor = when (signalLevel) {
        GpsSignalLevel.STRONG -> SJTU_RUN_GREEN
        GpsSignalLevel.MEDIUM -> Color(0xFFF59E0B)
        GpsSignalLevel.WEAK -> Color(0xFFEF4444)
        GpsSignalLevel.SEARCHING -> Color(0xFF94A3B8)
    }
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.94f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)),
        shadowElevation = 4.dp
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(dotColor)
            )
            val accSuffix = accuracyM?.let { " ±${it.toInt()}m" } ?: ""
            Text(
                "${signalLevel.label}$accSuffix",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Medium,
                color = MaterialTheme.colorScheme.onSurface
            )
        }
    }
}

@Composable
private fun SportMetricColumn(
    label: String,
    value: String,
    subValue: String? = null
) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            value,
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            fontFamily = FontFamily.Monospace,
            color = MaterialTheme.colorScheme.onSurface
        )
        if (subValue != null) {
            Text(
                subValue,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.primary
            )
        }
        Spacer(modifier = Modifier.height(2.dp))
        Text(
            label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@Composable
private fun CircleControlButton(
    label: String,
    containerColor: Color,
    onClick: () -> Unit,
    icon: @Composable () -> Unit
) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Surface(
            onClick = onClick,
            shape = CircleShape,
            color = containerColor,
            shadowElevation = 6.dp,
            modifier = Modifier.size(76.dp)
        ) {
            Box(contentAlignment = Alignment.Center) {
                icon()
            }
        }
        Spacer(modifier = Modifier.height(6.dp))
        Text(
            label,
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Medium,
            color = MaterialTheme.colorScheme.onSurface
        )
    }
}

@Composable
private fun HoldToFinishButton(
    onShortPress: () -> Unit,
    onFinished: () -> Unit,
    scope: kotlinx.coroutines.CoroutineScope
) {
    var progress by remember { mutableFloatStateOf(0f) }
    var holdJob by remember { mutableStateOf<Job?>(null) }

    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            modifier = Modifier
                .size(84.dp)
                .pointerInput(Unit) {
                    detectTapGestures(
                        onPress = {
                            holdJob?.cancel()
                            var completed = false
                            val startedAt = System.currentTimeMillis()
                            holdJob = scope.launch {
                                while (true) {
                                    val ratio = ((System.currentTimeMillis() - startedAt) / 1200f).coerceIn(0f, 1f)
                                    progress = ratio
                                    if (ratio >= 1f) {
                                        completed = true
                                        onFinished()
                                        break
                                    }
                                    delay(16L)
                                }
                            }
                            tryAwaitRelease()
                            if (!completed) {
                                holdJob?.cancel()
                                progress = 0f
                                onShortPress()
                            }
                        }
                    )
                },
            contentAlignment = Alignment.Center
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val strokeWidth = 5.dp.toPx()
                drawArc(
                    color = Color(0xFFBA1A1A).copy(alpha = 0.2f),
                    startAngle = -90f,
                    sweepAngle = 360f,
                    useCenter = false,
                    style = Stroke(width = strokeWidth, cap = StrokeCap.Round)
                )
                if (progress > 0f) {
                    drawArc(
                        color = Color(0xFFBA1A1A),
                        startAngle = -90f,
                        sweepAngle = 360f * progress,
                        useCenter = false,
                        style = Stroke(width = strokeWidth, cap = StrokeCap.Round)
                    )
                }
            }
            Box(
                modifier = Modifier
                    .size(70.dp)
                    .clip(CircleShape)
                    .background(Color(0xFFBA1A1A)),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    Icons.Filled.Stop,
                    contentDescription = "长按结束",
                    tint = Color.White,
                    modifier = Modifier.size(32.dp)
                )
            }
        }
        Spacer(modifier = Modifier.height(4.dp))
        Text(
            "长按结束",
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Medium,
            color = MaterialTheme.colorScheme.onSurface
        )
    }
}

@Composable
private fun GoRunSummaryView(
    summary: RecordedRunSummary,
    loggedIn: Boolean,
    uploading: Boolean,
    uploaded: Boolean,
    savedRouteName: String?,
    onSaveRoute: (String) -> Unit,
    onUploadRun: () -> Unit,
    onRequestLogin: () -> Unit,
    onExit: () -> Unit
) {
    var wantSaveRoute by remember { mutableStateOf(true) }
    var routeNameInput by remember(summary.defaultRouteName) { mutableStateOf(summary.defaultRouteName) }
    var showDiscardConfirm by remember { mutableStateOf(false) }
    var showUncompliantConfirm by remember { mutableStateOf(false) }

    val tryClose = {
        if (!uploaded && savedRouteName == null && summary.canSaveRoute) {
            showDiscardConfirm = true
        } else {
            onExit()
        }
    }
    BackHandler(onBack = tryClose)

    val samples = remember(summary.points) { summary.toTrackSamples() }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .statusBarsPadding()
            .navigationBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = tryClose) {
                Icon(
                    Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = "返回",
                    tint = MaterialTheme.colorScheme.onBackground
                )
            }
            Icon(
                Icons.AutoMirrored.Filled.DirectionsRun,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(22.dp)
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text(
                "跑步结算",
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.onBackground
            )
        }

        // 本次实际轨迹地图全览
        Surface(
            shape = RoundedCornerShape(20.dp),
            color = LocalAppColors.current.card,
            contentColor = MaterialTheme.colorScheme.onSurface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
        ) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(210.dp)
                        .clip(RoundedCornerShape(14.dp))
                ) {
                    RoutePreviewCanvas(samples = samples, modifier = Modifier.fillMaxSize())
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        String.format(Locale.ROOT, "%.2f km", summary.distanceM / 1000.0),
                        style = MaterialTheme.typography.headlineMedium,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(
                        "${summary.points.size} 个 GPS 点",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    SportMetricColumn("用时", formatElapsedClock(summary.durationSec * 1000L))
                    SportMetricColumn(
                        "平均配速",
                        if (summary.avgPaceSecPerKm > 0) formatPaceSec(summary.avgPaceSecPerKm) else "--'--\""
                    )
                    SportMetricColumn("步数", "${summary.steps}")
                    SportMetricColumn("热量", "${summary.caloriesKcal} kcal")
                }
            }
        }

        // 学校规则达标状态提示
        Surface(
            shape = RoundedCornerShape(16.dp),
            color = if (summary.isRuleCompliant) {
                SJTU_RUN_GREEN.copy(alpha = 0.12f)
            } else {
                LocalAppColors.current.warning.copy(alpha = 0.14f)
            },
            contentColor = MaterialTheme.colorScheme.onSurface,
            border = BorderStroke(
                1.dp,
                if (summary.isRuleCompliant) SJTU_RUN_GREEN.copy(alpha = 0.4f)
                else LocalAppColors.current.warning.copy(alpha = 0.4f)
            )
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(14.dp),
                verticalAlignment = Alignment.Top,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(
                    if (summary.isRuleCompliant) Icons.Filled.CheckCircle else Icons.Outlined.Warning,
                    contentDescription = null,
                    tint = if (summary.isRuleCompliant) SJTU_RUN_GREEN else LocalAppColors.current.warning
                )
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        if (summary.isRuleCompliant) "符合学校校园跑规则，可上传本次记录" else "未完全满足学校规则（仍可自行决定是否上传）",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold
                    )
                    summary.ruleIssues.forEach { issue ->
                        Text("• $issue", style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        }

        // 选项 1：是否保存为固定路线
        Surface(
            shape = RoundedCornerShape(20.dp),
            color = LocalAppColors.current.card,
            contentColor = MaterialTheme.colorScheme.onSurface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Icon(Icons.Outlined.BookmarkAdd, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                        Column {
                            Text("保存这次的路线为固定路线", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                            Text("转换为 BD09 坐标存入「路线管理」，后续可直接复用", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    Switch(
                        checked = wantSaveRoute,
                        onCheckedChange = { wantSaveRoute = it },
                        enabled = savedRouteName == null && summary.canSaveRoute
                    )
                }

                if (savedRouteName != null) {
                    Text(
                        "已保存为固定路线「$savedRouteName」",
                        style = MaterialTheme.typography.bodyMedium,
                        color = SJTU_RUN_GREEN,
                        fontWeight = FontWeight.SemiBold
                    )
                } else if (!summary.canSaveRoute) {
                    Text(
                        "有效轨迹点不足 2 个，无法保存为固定路线",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                } else if (wantSaveRoute) {
                    OutlinedTextField(
                        value = routeNameInput,
                        onValueChange = { routeNameInput = it },
                        label = { Text("固定路线名称") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    FilledTonalButton(
                        onClick = { onSaveRoute(routeNameInput) },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text("保存为固定路线")
                    }
                }
            }
        }

        // 选项 2：是否上传这次跑步记录
        Surface(
            shape = RoundedCornerShape(20.dp),
            color = LocalAppColors.current.card,
            contentColor = MaterialTheme.colorScheme.onSurface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Icon(Icons.Filled.CloudUpload, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                    Column {
                        Text("上传这次跑步记录", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                        Text("使用本次实际采集的定位轨迹（GCJ02）上传至校园跑平台", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }

                if (uploaded) {
                    Text(
                        "本次跑步记录已上传成功",
                        style = MaterialTheme.typography.bodyMedium,
                        color = SJTU_RUN_GREEN,
                        fontWeight = FontWeight.SemiBold
                    )
                } else if (!loggedIn) {
                    Button(
                        onClick = onRequestLogin,
                        enabled = summary.canUpload,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text("登录 jAccount 并上传")
                    }
                } else {
                    Button(
                        onClick = {
                            if (summary.isRuleCompliant) {
                                onUploadRun()
                            } else {
                                showUncompliantConfirm = true
                            }
                        },
                        enabled = summary.canUpload && !uploading,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        if (uploading) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(18.dp),
                                strokeWidth = 2.dp,
                                color = Color.White
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            Text("正在上传...")
                        } else {
                            Text("确认上传本次跑步记录")
                        }
                    }
                }
            }
        }

        OutlinedButton(
            onClick = tryClose,
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(if (uploaded || savedRouteName != null) "完成并返回工作台" else "不上传/不保存，直接返回")
        }
    }

    if (showUncompliantConfirm) {
        AlertDialog(
            onDismissRequest = { showUncompliantConfirm = false },
            title = { Text("确认仍要上传？") },
            text = {
                Text(summary.ruleIssues.joinToString("\n") { "• $it" } + "\n\n确定仍要将本次记录上传吗？")
            },
            confirmButton = {
                Button(
                    onClick = {
                        showUncompliantConfirm = false
                        onUploadRun()
                    }
                ) {
                    Text("仍要上传")
                }
            },
            dismissButton = {
                TextButton(onClick = { showUncompliantConfirm = false }) {
                    Text("取消")
                }
            }
        )
    }

    if (showDiscardConfirm) {
        AlertDialog(
            onDismissRequest = { showDiscardConfirm = false },
            title = { Text("确定离开结算页？") },
            text = { Text("本次跑步记录尚未上传，也尚未保存为固定路线，离开后将清空本次临时记录。") },
            confirmButton = {
                TextButton(
                    onClick = {
                        showDiscardConfirm = false
                        onExit()
                    }
                ) {
                    Text("确认离开", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { showDiscardConfirm = false }) {
                    Text("留在本页")
                }
            }
        )
    }
}
