package com.sjtu.runner.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.automirrored.outlined.Login
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Map
import androidx.compose.material.icons.outlined.Repeat
import androidx.compose.material.icons.outlined.Route
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTopAppBarState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sjtu.runner.config.AppConfig
import com.sjtu.runner.route.RouteInfo
import com.sjtu.runner.ui.components.AboutPanel
import com.sjtu.runner.ui.components.ChoiceChips
import com.sjtu.runner.ui.components.CommitmentDialog
import com.sjtu.runner.ui.components.ConsoleLog
import com.sjtu.runner.ui.components.DistanceSlider
import com.sjtu.runner.ui.components.MenuDropdown
import com.sjtu.runner.ui.components.MenuOption
import com.sjtu.runner.ui.components.NumberField
import com.sjtu.runner.ui.components.PaceRangeSlider
import com.sjtu.runner.ui.components.formatPaceSec
import com.sjtu.runner.ui.components.RouteConflictDialog
import com.sjtu.runner.ui.components.RoutePreviewCanvas
import com.sjtu.runner.ui.components.SectionCard
import com.sjtu.runner.ui.components.SectionDivider
import com.sjtu.runner.ui.components.SemesterCalendar
import com.sjtu.runner.ui.components.SemesterCard
import com.sjtu.runner.ui.components.StatusCard
import com.sjtu.runner.ui.components.StatusPill
import com.sjtu.runner.ui.components.TimeField
import com.sjtu.runner.ui.theme.LocalAppColors
import com.sjtu.runner.viewmodel.LogEntry
import com.sjtu.runner.viewmodel.MainViewModel
import com.sjtu.runner.viewmodel.RouteDecision
import com.sjtu.runner.viewmodel.RoutePreview
import com.sjtu.runner.viewmodel.RunConfig
import com.sjtu.runner.viewmodel.TaskProgress
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private const val PREFS = "app_prefs"
private const val KEY_COMMITMENT_ACCEPTED = "commitment_accepted"

/** 底部导航四个独立页面：工作台 / 路线 / 日志 / 去跑步（关于软件由右上角 i 打开）。 */
private val NAV_TABS = listOf("工作台", "路线", "日志", "去跑步")

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainScreen(
    viewModel: MainViewModel,
    onNavigateToRouteDesign: () -> Unit,
    onReloginRequested: () -> Unit
) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences(PREFS, android.content.Context.MODE_PRIVATE) }

    val logs by viewModel.log.collectAsStateWithLifecycle()
    val running by viewModel.running.collectAsStateWithLifecycle()
    val progress by viewModel.progress.collectAsStateWithLifecycle()
    val routes by viewModel.routes.collectAsStateWithLifecycle()
    val selectedRoute by viewModel.selectedRoute.collectAsStateWithLifecycle()
    val preview by viewModel.preview.collectAsStateWithLifecycle()
    val conflict by viewModel.routeConflict.collectAsStateWithLifecycle()
    val reloginRequired by viewModel.reloginRequired.collectAsStateWithLifecycle()
    val loggedIn by viewModel.loggedIn.collectAsStateWithLifecycle()
    val semester by viewModel.semester.collectAsStateWithLifecycle()
    val notice by viewModel.notice.collectAsStateWithLifecycle()
    val skipExisting by viewModel.skipExisting.collectAsStateWithLifecycle()
    val smartFit by viewModel.smartFit.collectAsStateWithLifecycle()
    val paceRange by viewModel.paceRange.collectAsStateWithLifecycle()
    val autoPlanApplied by viewModel.autoPlanApplied.collectAsStateWithLifecycle()
    val goRunActive by viewModel.goRunActive.collectAsStateWithLifecycle()
    val recordedRun by viewModel.recordedRun.collectAsStateWithLifecycle()
    val recordedUploading by viewModel.recordedUploading.collectAsStateWithLifecycle()
    val recordedUploaded by viewModel.recordedUploaded.collectAsStateWithLifecycle()
    val recordedSavedRouteName by viewModel.recordedSavedRouteName.collectAsStateWithLifecycle()

    val configuration = LocalConfiguration.current
    val isCompact = configuration.screenHeightDp < 700
    val logHeight = if (isCompact) 150.dp else 210.dp
    val previewHeight = if (isCompact) 120.dp else 150.dp

    var tab by remember { mutableIntStateOf(0) }
    var days by remember { mutableIntStateOf(1) }
    var showCustomDays by remember { mutableStateOf(false) }
    var customDaysText by remember { mutableStateOf("") }
    var hour by remember { mutableIntStateOf(AppConfig.DEFAULT_RUN_HOUR) }
    var minute by remember { mutableIntStateOf(AppConfig.DEFAULT_RUN_MINUTE) }
    var second by remember { mutableIntStateOf(AppConfig.DEFAULT_RUN_SECOND) }
    var distanceKm by remember { mutableStateOf(AppConfig.DEFAULT_DISTANCE_KM) }
    var dateText by remember {
        mutableStateOf(LocalDate.now().minusDays(1).format(DateTimeFormatter.ISO_LOCAL_DATE))
    }
    var showDatePicker by remember { mutableStateOf(false) }
    var showExcessConfirm by remember { mutableStateOf(false) }
    var showAbout by remember { mutableStateOf(false) }
    var routeToDelete by remember { mutableStateOf<RouteInfo?>(null) }
    var commitmentAccepted by remember { mutableStateOf(prefs.getBoolean(KEY_COMMITMENT_ACCEPTED, false)) }

    val scrollState = rememberScrollState()

    val distanceRange = AppConfig.MIN_DISTANCE_KM.toFloat()..AppConfig.MAX_DISTANCE_KM.toFloat()
    val config = RunConfig(
        days = days,
        distanceKm = distanceKm,
        hour = hour,
        minute = minute,
        second = second,
        startDate = runCatching { LocalDate.parse(dateText) }.getOrElse { LocalDate.now().minusDays(1) },
        paceMinSec = paceRange.first,
        paceMaxSec = paceRange.second
    )
    LaunchedEffect(config) { viewModel.updateConfig(config) }

    // 自动排计划生效后把界面上的次数与距离一起对齐。
    LaunchedEffect(autoPlanApplied) {
        autoPlanApplied?.let { applied ->
            days = applied.runs
            distanceKm = applied.distanceKm
            showCustomDays = false
        }
    }

    // 浮层提示 5 秒后自动收起，和电脑版一样不再往下推内容。
    val noticeId = notice?.id
    LaunchedEffect(noticeId) {
        if (noticeId == null) return@LaunchedEffect
        delay(5000)
        viewModel.clearNotice()
    }

    Box(modifier = Modifier.fillMaxSize()) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            LocalAppColors.current.gradientStart.copy(alpha = 0.55f),
                            MaterialTheme.colorScheme.background
                        )
                    )
                )
        )

        val topAppBarBehavior = TopAppBarDefaults.pinnedScrollBehavior(rememberTopAppBarState())

        Scaffold(
            modifier = Modifier.nestedScroll(topAppBarBehavior.nestedScrollConnection),
            containerColor = Color.Transparent,
            contentColor = MaterialTheme.colorScheme.onBackground,
            topBar = {
                TopAppBar(
                    title = {
                        Row(
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(
                                Icons.AutoMirrored.Filled.DirectionsRun,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(26.dp)
                            )
                            Spacer(modifier = Modifier.width(10.dp))
                            Column {
                                Text("交我润", style = MaterialTheme.typography.titleLarge)
                                Text(
                                    "v${AppConfig.VERSION_NAME}",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    },
                    actions = {
                        IconButton(onClick = { showAbout = true }) {
                            Icon(Icons.Outlined.Info, contentDescription = "关于软件与检查更新")
                        }
                        IconButton(onClick = onReloginRequested) {
                            Icon(
                                imageVector = if (loggedIn) Icons.Filled.VerifiedUser else Icons.AutoMirrored.Outlined.Login,
                                contentDescription = if (loggedIn) "账号已登录，点击切换或重新登录" else "登录 jAccount",
                                tint = if (loggedIn) MaterialTheme.colorScheme.primary else LocalAppColors.current.warning
                            )
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = Color.Transparent,
                        scrolledContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                        titleContentColor = MaterialTheme.colorScheme.onSurface,
                        actionIconContentColor = MaterialTheme.colorScheme.onSurface
                    ),
                    scrollBehavior = topAppBarBehavior
                )
            },
            bottomBar = {
                Column {
                    if (tab == 0) {
                        BottomActionBar(
                            running = running,
                            canStart = selectedRoute != null,
                            onStart = {
                                val rem = semester.remainingKm
                                if (loggedIn && rem != null && days * distanceKm > rem + 1e-6) {
                                    showExcessConfirm = true
                                } else {
                                    viewModel.startUpload(config)
                                }
                            },
                            onStop = { viewModel.stopUpload() },
                            onPreview = {
                                tab = 1
                                viewModel.previewRoute()
                            }
                        )
                    } else if (running) {
                        // 其他页面只留一条紧凑状态栏，和电脑版的 44px 卡片一致。
                        CompactRunningBar(progress = progress, onStop = { viewModel.stopUpload() })
                    }
                    NavigationBar(
                        containerColor = MaterialTheme.colorScheme.surfaceContainer,
                        contentColor = MaterialTheme.colorScheme.onSurface
                    ) {
                        NAV_TABS.forEachIndexed { index, label ->
                            NavigationBarItem(
                                selected = tab == index,
                                onClick = { tab = index },
                                icon = {
                                    Icon(
                                        imageVector = when (index) {
                                            0 -> Icons.Outlined.Tune
                                            1 -> Icons.Outlined.Route
                                            2 -> Icons.Outlined.Terminal
                                            else -> Icons.AutoMirrored.Filled.DirectionsRun
                                        },
                                        contentDescription = label
                                    )
                                },
                                label = { Text(label, maxLines = 1) }
                            )
                        }
                    }
                }
            }
        ) { innerPadding ->
            Box(modifier = Modifier.fillMaxSize()) {
                Column(
                    modifier = Modifier
                        .padding(innerPadding)
                        .fillMaxWidth()
                        .verticalScroll(scrollState)
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    when (tab) {
                        0 -> {
                            StatusCard(
                                progress = progress,
                                headline = "${days} 次 · %.1f km".format(distanceKm),
                                stats = listOf(
                                    "次数" to days.toString(),
                                    "距离" to "%.1f km".format(distanceKm),
                                    "配速" to "${formatPaceSec(paceRange.first)}–${formatPaceSec(paceRange.second)}"
                                )
                            )
                            SemesterCard(
                                loggedIn = loggedIn,
                                kmText = semester.kmText,
                                percentText = semester.percentText
                            )
                            if (reloginRequired) {
                                ReloginBanner(onRelogin = onReloginRequested)
                            }
                            TaskSettingsCard(
                                days = days,
                                showCustomDays = showCustomDays,
                                customDaysText = customDaysText,
                                hour = hour,
                                minute = minute,
                                second = second,
                                distanceKm = distanceKm,
                                paceMinSec = paceRange.first,
                                paceMaxSec = paceRange.second,
                                dateText = dateText,
                                running = running,
                                onDaysChange = { days = it },
                                onShowCustomDays = {
                                    showCustomDays = true
                                    customDaysText = days.toString()
                                },
                                onCustomDaysCancel = { showCustomDays = false },
                                onCustomDaysTextChange = { customDaysText = it },
                                onCustomDaysCommit = {
                                    days = customDaysText.toIntOrNull()
                                        ?.coerceIn(1, AppConfig.MAX_RUN_TIMES) ?: days
                                    showCustomDays = false
                                },
                                onTimeChange = { h, m, s ->
                                    hour = h
                                    minute = m
                                    second = s
                                },
                                onPickDate = { showDatePicker = true },
                                onDistanceChange = { distanceKm = it },
                                onPaceRangeChange = { lo, hi -> viewModel.setPaceRange(lo, hi) }
                            )
                            DisclaimerNotice()
                        }

                        1 -> {
                            RouteCard(
                                routes = routes,
                                selectedRoute = selectedRoute,
                                preview = preview,
                                previewHeight = previewHeight,
                                running = running,
                                smartFit = smartFit,
                                onSmartFitChange = { viewModel.setSmartFit(it) },
                                onNavigateToRouteDesign = onNavigateToRouteDesign,
                                onSelectRoute = { route -> viewModel.selectRoute(route) },
                                onPreviewRoute = { viewModel.previewRoute() },
                                onDeleteRoute = { routeToDelete = it }
                            )
                            DisclaimerNotice()
                        }

                        2 -> {
                            SemesterCalendar(
                                loggedIn = loggedIn,
                                weeks = semester.weeks
                            )
                            SkipExistingRow(
                                checked = skipExisting,
                                enabled = !running,
                                onCheckedChange = { viewModel.setSkipExisting(it) }
                            )
                            LogCard(
                                logs = logs,
                                running = running,
                                logHeight = logHeight,
                                onClear = { viewModel.clearLogs() }
                            )
                        }

                        else -> {
                            GoRunTabContent(
                                enabled = !running,
                                loggedIn = loggedIn,
                                onStartGoRun = { viewModel.openGoRun() }
                            )
                        }
                    }

                    Spacer(modifier = Modifier.height(8.dp))
                }

                NoticeOverlay(
                    notice = notice,
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .padding(horizontal = 16.dp)
                        .padding(top = innerPadding.calculateTopPadding() + 8.dp)
                )
            }
        }

        if (goRunActive) {
            GoRunScreen(
                summary = recordedRun,
                loggedIn = loggedIn,
                uploading = recordedUploading,
                uploaded = recordedUploaded,
                savedRouteName = recordedSavedRouteName,
                onFinishRun = { viewModel.setRecordedRun(it) },
                onSaveRoute = { viewModel.saveRecordedRoute(it) },
                onUploadRun = { viewModel.uploadRecordedRun() },
                onRequestLogin = onReloginRequested,
                onExit = { viewModel.closeGoRun() }
            )
            NoticeOverlay(
                notice = notice,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(horizontal = 16.dp)
                    .padding(top = 48.dp)
            )
        }
    }

    if (showDatePicker) {
        val datePickerState = rememberDatePickerState(
            initialSelectedDateMillis = config.startDate
                .atStartOfDay(ZoneId.of("UTC"))
                .toInstant()
                .toEpochMilli()
        )
        DatePickerDialog(
            onDismissRequest = { showDatePicker = false },
            confirmButton = {
                TextButton(onClick = {
                    datePickerState.selectedDateMillis?.let { millis ->
                        dateText = Instant.ofEpochMilli(millis)
                            .atZone(ZoneId.of("UTC"))
                            .toLocalDate()
                            .format(DateTimeFormatter.ISO_LOCAL_DATE)
                    }
                    showDatePicker = false
                }) { Text("确定") }
            },
            dismissButton = {
                TextButton(onClick = { showDatePicker = false }) { Text("取消") }
            }
        ) {
            DatePicker(state = datePickerState)
        }
    }

    if (showExcessConfirm) {
        val rem = semester.remainingKm ?: 0.0
        val planned = days * distanceKm
        val message = if (rem <= 0.0) {
            "本学期已达标，本次上传记录将不计入成绩。是否继续？"
        } else {
            "本次计划 %.2f km，超出本学期剩余缺口 %.2f km；超出部分将不计入成绩（已按时间正序上传，较早日期优先计分）。是否继续？".format(planned, rem)
        }
        AlertDialog(
            onDismissRequest = { showExcessConfirm = false },
            title = { Text("超额里程提醒") },
            text = { Text(message) },
            confirmButton = {
                TextButton(onClick = {
                    showExcessConfirm = false
                    viewModel.startUpload(config)
                }) { Text("继续上传") }
            },
            dismissButton = {
                TextButton(onClick = { showExcessConfirm = false }) { Text("取消") }
            }
        )
    }

    conflict?.let { routeConflict ->
        RouteConflictDialog(
            conflict = routeConflict,
            onDecision = { decision -> viewModel.resolveRouteConflict(decision) }
        )
    }

    routeToDelete?.let { route ->
        AlertDialog(
            onDismissRequest = { routeToDelete = null },
            title = { Text("删除路线") },
            text = { Text("确定要删除路线「${route.name}」吗？该操作不可撤销。") },
            confirmButton = {
                TextButton(
                    onClick = {
                        viewModel.deleteRoute(route)
                        routeToDelete = null
                    }
                ) { Text("删除", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = {
                TextButton(onClick = { routeToDelete = null }) { Text("取消") }
            }
        )
    }

    if (showAbout) {
        Dialog(
            onDismissRequest = { showAbout = false },
            properties = DialogProperties(usePlatformDefaultWidth = false)
        ) {
            Surface(
                shape = RoundedCornerShape(28.dp),
                color = MaterialTheme.colorScheme.surfaceContainerHigh,
                contentColor = MaterialTheme.colorScheme.onSurface,
                tonalElevation = 6.dp,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 24.dp)
            ) {
                Column(modifier = Modifier.fillMaxWidth()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(start = 20.dp, end = 8.dp, top = 12.dp, bottom = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(
                            "关于软件",
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.SemiBold
                        )
                        IconButton(onClick = { showAbout = false }) {
                            Icon(Icons.Outlined.Close, contentDescription = "关闭")
                        }
                    }
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        AboutPanel()
                    }
                }
            }
        }
    }

    if (!commitmentAccepted) {
        CommitmentDialog(
            onAccept = {
                prefs.edit().putBoolean(KEY_COMMITMENT_ACCEPTED, true).apply()
                commitmentAccepted = true
            },
            onDecline = { (context as? android.app.Activity)?.finish() }
        )
    }
}

/** 跑步路线卡片：仅在「路线管理」页展示，负责路线选择、预览与删除。 */
@Composable
private fun RouteCard(
    routes: List<RouteInfo>,
    selectedRoute: RouteInfo?,
    preview: RoutePreview?,
    previewHeight: Dp,
    running: Boolean,
    smartFit: Boolean,
    onSmartFitChange: (Boolean) -> Unit,
    onNavigateToRouteDesign: () -> Unit,
    onSelectRoute: (RouteInfo) -> Unit,
    onPreviewRoute: () -> Unit,
    onDeleteRoute: (RouteInfo?) -> Unit
) {
    SectionCard(
        title = "跑步路线",
        icon = Icons.Outlined.Route,
        supporting = selectedRoute?.let { "${it.pointCount} 个坐标点" } ?: "请选择路线",
        action = {
            IconButton(onClick = onNavigateToRouteDesign) {
                Icon(Icons.Outlined.Add, contentDescription = "设计新路线")
            }
        }
    ) {
        MenuDropdown(
            value = selectedRoute?.name ?: "请选择路线",
            label = "预设路线",
            modifier = Modifier.fillMaxWidth(),
            options = routes.map { route ->
                MenuOption(
                    key = route.id,
                    title = route.name,
                    subtitle = "${route.pointCount} 个点" + if (route.isDefault) " · 内置" else "",
                    selected = selectedRoute?.id == route.id
                )
            },
            onSelect = { option ->
                routes.firstOrNull { it.id == option.key }?.let(onSelectRoute)
            }
        )

        RoutePreviewCanvas(
            samples = preview?.samples ?: emptyList(),
            jumpCount = preview?.jumpCount ?: 0,
            modifier = Modifier
                .fillMaxWidth()
                .height(previewHeight)
                .clip(RoundedCornerShape(14.dp))
                .background(LocalAppColors.current.cardLow)
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    preview?.title ?: "路线预览",
                    style = MaterialTheme.typography.titleSmall
                )
                Text(
                    preview?.summary ?: "点击「预览路线」按当前设置离线生成",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            val jumps = preview?.jumpCount ?: 0
            if (jumps > 0) {
                StatusPill(text = "$jumps 处跳段", color = MaterialTheme.colorScheme.error)
            }
        }

        SectionDivider()

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(enabled = !running) { onSmartFitChange(!smartFit) },
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text("智能几何拟合补点", style = MaterialTheme.typography.titleSmall)
                Text(
                    "自动识别操场椭圆跑道或道路转弯，本地圆角化并均匀补点。",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Spacer(modifier = Modifier.width(8.dp))
            Switch(checked = smartFit, onCheckedChange = onSmartFitChange, enabled = !running)
        }

        SectionDivider()

        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(
                onClick = onPreviewRoute,
                enabled = !running && selectedRoute != null,
                modifier = Modifier.weight(1f)
            ) {
                Icon(Icons.Outlined.Map, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.width(6.dp))
                Text("预览路线")
            }
            OutlinedButton(
                onClick = { onDeleteRoute(selectedRoute) },
                enabled = !running && selectedRoute != null && !selectedRoute.isDefault,
                modifier = Modifier.weight(1f)
            ) {
                Icon(
                    Icons.Outlined.Delete,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp),
                    tint = MaterialTheme.colorScheme.error
                )
                Spacer(modifier = Modifier.width(6.dp))
                Text("删除路线")
            }
        }

        FilledTonalButton(
            onClick = onNavigateToRouteDesign,
            enabled = !running,
            modifier = Modifier.fillMaxWidth()
        ) {
            Icon(Icons.Outlined.Add, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(modifier = Modifier.width(6.dp))
            Text("设计新路线")
        }
    }
}

/** 任务设置卡片：统一使用 Material 3 分段按钮、时间/日期选择器与滑块，结构对齐且暗色可读。 */
@Composable
private fun TaskSettingsCard(
    days: Int,
    showCustomDays: Boolean,
    customDaysText: String,
    hour: Int,
    minute: Int,
    second: Int,
    distanceKm: Double,
    paceMinSec: Int,
    paceMaxSec: Int,
    dateText: String,
    running: Boolean,
    onDaysChange: (Int) -> Unit,
    onShowCustomDays: () -> Unit,
    onCustomDaysCancel: () -> Unit,
    onCustomDaysTextChange: (String) -> Unit,
    onCustomDaysCommit: () -> Unit,
    onTimeChange: (Int, Int, Int) -> Unit,
    onPickDate: () -> Unit,
    onDistanceChange: (Double) -> Unit,
    onPaceRangeChange: (Int, Int) -> Unit
) {
    val presetDays = remember { setOf("1", "3", "5", "7", "10", "15", "30") }
    val selectedDayChip = if (showCustomDays || days.toString() !in presetDays) "自定义" else days.toString()

    SectionCard(title = "任务设置", icon = Icons.Outlined.Tune) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    Icons.Outlined.Repeat,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp),
                    tint = MaterialTheme.colorScheme.primary
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text("跑步次数", style = MaterialTheme.typography.titleSmall)
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    "$days 次",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary
                )
            }
            if (!showCustomDays) {
                ChoiceChips(
                    options = listOf("1", "3", "5", "7", "10", "15", "30", "自定义"),
                    selected = selectedDayChip,
                    enabled = !running,
                    onSelect = { option ->
                        if (option == "自定义") {
                            onShowCustomDays()
                        } else {
                            option.toIntOrNull()?.let(onDaysChange)
                        }
                    }
                )
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    NumberField(
                        value = customDaysText,
                        onValueChange = onCustomDaysTextChange,
                        enabled = !running,
                        modifier = Modifier.weight(1f),
                        label = "输入次数 (1–${AppConfig.MAX_RUN_TIMES})",
                        maxLength = 2
                    )
                    FilledTonalButton(onClick = onCustomDaysCommit, enabled = !running) { Text("确定") }
                    TextButton(onClick = onCustomDaysCancel, enabled = !running) { Text("取消") }
                }
            }
        }

        SectionDivider()

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    Icons.Outlined.Schedule,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp),
                    tint = MaterialTheme.colorScheme.primary
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text("开始时间", style = MaterialTheme.typography.titleSmall)
            }
            TimeField(
                hour = hour,
                minute = minute,
                second = second,
                enabled = !running,
                onChange = onTimeChange
            )
        }

        SectionDivider()

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    Icons.Outlined.CalendarMonth,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp),
                    tint = MaterialTheme.colorScheme.primary
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text("结束日期", style = MaterialTheme.typography.titleSmall)
            }
            val dateInteraction = remember { MutableInteractionSource() }
            LaunchedEffect(dateInteraction, running) {
                dateInteraction.interactions.collect { interaction ->
                    if (interaction is PressInteraction.Release && !running) {
                        onPickDate()
                    }
                }
            }
            OutlinedTextField(
                value = dateText,
                onValueChange = {},
                readOnly = true,
                enabled = !running,
                singleLine = true,
                shape = RoundedCornerShape(14.dp),
                label = { Text("YYYY-MM-DD") },
                trailingIcon = {
                    IconButton(onClick = { if (!running) onPickDate() }, enabled = !running) {
                        Icon(Icons.Outlined.CalendarMonth, contentDescription = "选择日期")
                    }
                },
                interactionSource = dateInteraction,
                modifier = Modifier.fillMaxWidth(),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = MaterialTheme.colorScheme.primary,
                    unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant,
                    focusedLabelColor = MaterialTheme.colorScheme.primary
                )
            )
        }

        SectionDivider()

        DistanceSlider(
            distanceKm = distanceKm,
            onDistanceChange = onDistanceChange,
            valueRange = AppConfig.MIN_DISTANCE_KM.toFloat()..AppConfig.MAX_DISTANCE_KM.toFloat(),
            enabled = !running
        )

        SectionDivider()

        PaceRangeSlider(
            paceMinSec = paceMinSec,
            paceMaxSec = paceMaxSec,
            distanceKm = distanceKm,
            enabled = !running,
            onPaceRangeChange = onPaceRangeChange
        )
    }
}

/** 「跳过已有记录的日期」开关，样式与常驻使用警告一致，只是换成成功色。 */
@Composable
private fun SkipExistingRow(
    checked: Boolean,
    enabled: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    val appColors = LocalAppColors.current
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = appColors.success.copy(alpha = 0.14f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(1.dp, appColors.success.copy(alpha = 0.35f))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(enabled = enabled) { onCheckedChange(!checked) }
                .padding(start = 4.dp, end = 14.dp, top = 4.dp, bottom = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Checkbox(checked = checked, onCheckedChange = onCheckedChange, enabled = enabled)
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    "跳过已有记录的日期",
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.Medium,
                    fontSize = 13.sp,
                    color = MaterialTheme.colorScheme.onSurface
                )
                Text(
                    "已有记录的那几天挪到更早日期。",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
}

@Composable
private fun LogCard(
    logs: List<LogEntry>,
    running: Boolean,
    logHeight: Dp,
    onClear: () -> Unit
) {
    SectionCard(
        title = "运行日志",
        icon = Icons.Outlined.Terminal,
        supporting = if (running) "任务运行中" else "共 ${logs.size} 条记录",
        action = {
            if (!running && logs.isNotEmpty()) {
                TextButton(onClick = onClear) { Text("清空") }
            }
        }
    ) {
        ConsoleLog(
            entries = logs,
            modifier = Modifier
                .fillMaxWidth()
                .height(logHeight)
                .clip(RoundedCornerShape(14.dp))
        )
    }
}

/** 浮层提示：贴在顶栏下方浮在内容之上，不再把下方内容往下推。 */
@Composable
private fun NoticeOverlay(notice: com.sjtu.runner.viewmodel.Notice?, modifier: Modifier = Modifier) {
    var lastText by remember { mutableStateOf("") }
    LaunchedEffect(notice) { notice?.let { lastText = it.text } }

    AnimatedVisibility(
        visible = notice != null,
        enter = fadeIn(),
        exit = fadeOut(),
        modifier = modifier
    ) {
        Surface(
            shape = RoundedCornerShape(14.dp),
            color = LocalAppColors.current.cardHigh,
            contentColor = MaterialTheme.colorScheme.primary,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.primary)
        ) {
            Text(
                lastText,
                style = MaterialTheme.typography.bodyMedium,
                fontSize = 13.sp,
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)
            )
        }
    }
}

/** 与电脑版主界面一致：常驻醒目使用警告。 */
@Composable
private fun DisclaimerNotice() {
    val appColors = LocalAppColors.current
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = appColors.warning.copy(alpha = 0.12f),
        contentColor = MaterialTheme.colorScheme.onSurface,
        border = BorderStroke(1.dp, appColors.warning.copy(alpha = 0.35f))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.Top
        ) {
            Icon(
                imageVector = Icons.Outlined.Warning,
                contentDescription = null,
                modifier = Modifier.size(18.dp),
                tint = appColors.warning
            )
            Spacer(modifier = Modifier.width(10.dp))
            Text(
                "本项目仅供学习、研究和技术测试，请勿用于伪造运动数据或规避体育锻炼要求。",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurface,
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun CompactRunningBar(progress: TaskProgress, onStop: () -> Unit) {
    Surface(
        color = MaterialTheme.colorScheme.surfaceContainer,
        contentColor = MaterialTheme.colorScheme.onSurface,
        tonalElevation = 2.dp
    ) {
        Column {
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    progress.status.label,
                    style = MaterialTheme.typography.bodyMedium,
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.weight(1f)
                )
                Button(
                    onClick = onStop,
                    modifier = Modifier.height(36.dp),
                    shape = RoundedCornerShape(12.dp),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = MaterialTheme.colorScheme.error,
                        contentColor = MaterialTheme.colorScheme.onError
                    )
                ) {
                    Icon(Icons.Filled.Stop, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(modifier = Modifier.width(6.dp))
                    Text("停止任务", fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

@Composable
private fun BottomActionBar(
    running: Boolean,
    canStart: Boolean,
    onStart: () -> Unit,
    onStop: () -> Unit,
    onPreview: () -> Unit
) {
    Surface(
        color = MaterialTheme.colorScheme.surfaceContainer,
        contentColor = MaterialTheme.colorScheme.onSurface,
        tonalElevation = 2.dp
    ) {
        Column {
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
            FilledTonalButton(
                onClick = onPreview,
                enabled = !running,
                modifier = Modifier
                    .weight(0.9f)
                    .height(52.dp),
                shape = RoundedCornerShape(16.dp),
                colors = ButtonDefaults.filledTonalButtonColors(
                    containerColor = MaterialTheme.colorScheme.secondaryContainer,
                    contentColor = MaterialTheme.colorScheme.onSecondaryContainer
                )
            ) {
                Icon(Icons.Outlined.Map, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.width(6.dp))
                Text("预览")
            }
            if (running) {
                Button(
                    onClick = onStop,
                    modifier = Modifier
                        .weight(1.1f)
                        .height(52.dp),
                    shape = RoundedCornerShape(16.dp),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = MaterialTheme.colorScheme.error,
                        contentColor = MaterialTheme.colorScheme.onError
                    )
                ) {
                    Icon(Icons.Filled.Stop, contentDescription = null)
                    Spacer(modifier = Modifier.width(6.dp))
                    Text("停止任务", fontWeight = FontWeight.SemiBold)
                }
            } else {
                Button(
                    onClick = onStart,
                    enabled = canStart,
                    modifier = Modifier
                        .weight(1.1f)
                        .height(52.dp),
                    shape = RoundedCornerShape(16.dp)
                ) {
                    Icon(Icons.Filled.PlayArrow, contentDescription = null)
                    Spacer(modifier = Modifier.width(6.dp))
                    Text("开始任务", fontWeight = FontWeight.SemiBold)
                }
            }
        }
        }
    }
}

@Composable
private fun GoRunTabContent(
    enabled: Boolean,
    loggedIn: Boolean,
    onStartGoRun: () -> Unit
) {
    SectionCard(
        elevated = true,
        icon = Icons.AutoMirrored.Filled.DirectionsRun,
        title = "去跑步",
        supporting = "实时 GPS 记录，结束后可上传或存为路线"
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                "• 达标要求：单次 ≥ %.2f km，配速 3'00\"–9'00\"/km".format(AppConfig.MIN_DISTANCE_KM),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                "• 仅在跟跑时使用前台定位；支持暂停、继续与长按结束，结束后可选择上传（%s）或保存为路线".format(
                    if (loggedIn) "已登录" else "可先跑完再登录"
                ),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Spacer(modifier = Modifier.height(4.dp))
            Button(
                onClick = onStartGoRun,
                enabled = enabled,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(50.dp),
                shape = RoundedCornerShape(16.dp)
            ) {
                Icon(Icons.Filled.PlayArrow, contentDescription = null)
                Spacer(modifier = Modifier.width(6.dp))
                Text(
                    if (enabled) "开始去跑步" else "批量任务运行中，请先停止",
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
    DisclaimerNotice()
}

@Composable
private fun ReloginBanner(onRelogin: () -> Unit) {
    SectionCard(
        elevated = true,
        icon = Icons.Outlined.Warning,
        title = "Cookie 已过期"
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "登录状态失效，请重新登录后继续上传。",
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.weight(1f)
            )
            Spacer(modifier = Modifier.width(10.dp))
            FilledTonalButton(onClick = onRelogin) { Text("登录") }
        }
    }
}
