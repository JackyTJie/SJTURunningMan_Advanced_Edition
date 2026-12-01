package com.sjtu.runner.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Keyboard
import androidx.compose.material.icons.outlined.Remove
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material.icons.outlined.Straighten
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.RangeSlider
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimeInput
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sjtu.runner.config.AppConfig
import kotlin.math.roundToInt

/** 等宽分组的 Material 3 分段选项网格（如 2 行 × 4 列），左右对齐且带完整主题适配。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ChoiceChips(
    options: List<String>,
    selected: String,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    maxItemsInEachRow: Int = 4
) {
    val rows = remember(options, maxItemsInEachRow) { options.chunked(maxItemsInEachRow) }
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        rows.forEach { rowOptions ->
            SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                rowOptions.forEachIndexed { index, option ->
                    val isSelected = option == selected
                    SegmentedButton(
                        selected = isSelected,
                        onClick = { onSelect(option) },
                        enabled = enabled,
                        shape = SegmentedButtonDefaults.itemShape(
                            index = index,
                            count = rowOptions.size,
                            baseShape = RoundedCornerShape(12.dp)
                        ),
                        icon = {},
                        colors = SegmentedButtonDefaults.colors(
                            activeContainerColor = MaterialTheme.colorScheme.secondaryContainer,
                            activeContentColor = MaterialTheme.colorScheme.onSecondaryContainer,
                            activeBorderColor = MaterialTheme.colorScheme.primary,
                            inactiveContainerColor = Color.Transparent,
                            inactiveContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            inactiveBorderColor = MaterialTheme.colorScheme.outlineVariant
                        )
                    ) {
                        Text(
                            option,
                            maxLines = 1,
                            softWrap = false,
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun NumberField(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    width: Dp = 64.dp,
    label: String? = null,
    enabled: Boolean = true,
    maxLength: Int = 3
) {
    OutlinedTextField(
        value = value,
        onValueChange = { onValueChange(it.filter(Char::isDigit).take(maxLength)) },
        enabled = enabled,
        modifier = modifier.width(width),
        label = label?.let { { Text(it) } },
        singleLine = true,
        shape = RoundedCornerShape(14.dp),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
        textStyle = LocalTextStyle.current.copy(fontWeight = FontWeight.Medium),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = MaterialTheme.colorScheme.primary,
            unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant,
            focusedLabelColor = MaterialTheme.colorScheme.primary
        )
    )
}

/** 统一 Material 3 只读框 + 官方 TimePicker / TimeInput 弹窗（含秒数微调）。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimeField(
    hour: Int,
    minute: Int,
    second: Int,
    enabled: Boolean = true,
    onChange: (Int, Int, Int) -> Unit,
    modifier: Modifier = Modifier
) {
    var showPicker by remember { mutableStateOf(false) }
    val interactionSource = remember { MutableInteractionSource() }
    LaunchedEffect(interactionSource, enabled) {
        interactionSource.interactions.collect { interaction ->
            if (interaction is PressInteraction.Release && enabled) {
                showPicker = true
            }
        }
    }

    OutlinedTextField(
        value = "%02d:%02d:%02d".format(hour, minute, second),
        onValueChange = {},
        readOnly = true,
        enabled = enabled,
        singleLine = true,
        shape = RoundedCornerShape(14.dp),
        label = { Text("HH:MM:SS") },
        supportingText = { Text("每次跑步自动加入 ±10 分钟 / ±30 秒随机波动") },
        trailingIcon = {
            IconButton(
                onClick = { if (enabled) showPicker = true },
                enabled = enabled
            ) {
                Icon(Icons.Outlined.Schedule, contentDescription = "选择开始时间")
            }
        },
        interactionSource = interactionSource,
        modifier = modifier.fillMaxWidth(),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = MaterialTheme.colorScheme.primary,
            unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant,
            focusedLabelColor = MaterialTheme.colorScheme.primary
        )
    )

    if (showPicker) {
        val pickerState = rememberTimePickerState(
            initialHour = hour.coerceIn(0, 23),
            initialMinute = minute.coerceIn(0, 59),
            is24Hour = true
        )
        var useKeyboardInput by remember { mutableStateOf(false) }
        var tempSecond by remember(second) { mutableIntStateOf(second.coerceIn(0, 59)) }

        AlertDialog(
            onDismissRequest = { showPicker = false },
            title = {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text("选择开始时间", style = MaterialTheme.typography.titleMedium)
                    IconButton(onClick = { useKeyboardInput = !useKeyboardInput }) {
                        Icon(
                            if (useKeyboardInput) Icons.Outlined.Schedule else Icons.Outlined.Keyboard,
                            contentDescription = if (useKeyboardInput) "切换到时钟表盘" else "切换到键盘输入"
                        )
                    }
                }
            },
            text = {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    if (useKeyboardInput) {
                        TimeInput(state = pickerState)
                    } else {
                        TimePicker(state = pickerState)
                    }
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(
                            "秒数",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            FilledTonalIconButton(
                                onClick = { tempSecond = (tempSecond + 59) % 60 },
                                modifier = Modifier.size(34.dp)
                            ) {
                                Icon(Icons.Outlined.Remove, contentDescription = "减少 1 秒", modifier = Modifier.size(18.dp))
                            }
                            Text(
                                "%02d 秒".format(tempSecond),
                                style = MaterialTheme.typography.titleSmall,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.primary
                            )
                            FilledTonalIconButton(
                                onClick = { tempSecond = (tempSecond + 1) % 60 },
                                modifier = Modifier.size(34.dp)
                            ) {
                                Icon(Icons.Outlined.Add, contentDescription = "增加 1 秒", modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                }
            },
            confirmButton = {
                Button(
                    onClick = {
                        onChange(pickerState.hour, pickerState.minute, tempSecond)
                        showPicker = false
                    }
                ) { Text("确定") }
            },
            dismissButton = {
                TextButton(onClick = { showPicker = false }) { Text("取消") }
            }
        )
    }
}

@Composable
fun DistanceSlider(
    distanceKm: Double,
    onDistanceChange: (Double) -> Unit,
    valueRange: ClosedFloatingPointRange<Float>,
    enabled: Boolean = true,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                Icons.Outlined.Straighten,
                contentDescription = null,
                modifier = Modifier.size(18.dp),
                tint = MaterialTheme.colorScheme.primary
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text("目标距离", style = MaterialTheme.typography.titleSmall)
            Spacer(modifier = Modifier.weight(1f))
            Text(
                text = "%.2f km".format(distanceKm),
                style = MaterialTheme.typography.titleSmall,
                fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary
            )
        }
        Slider(
            value = distanceKm.toFloat().coerceIn(valueRange.start, valueRange.endInclusive),
            onValueChange = { onDistanceChange((it * 10).roundToInt() / 10.0) },
            enabled = enabled,
            valueRange = valueRange,
            steps = (((valueRange.endInclusive - valueRange.start) * 10).toInt() - 1).coerceAtLeast(0),
            colors = SliderDefaults.colors(
                thumbColor = MaterialTheme.colorScheme.primary,
                activeTrackColor = MaterialTheme.colorScheme.primary,
                inactiveTrackColor = MaterialTheme.colorScheme.surfaceContainerHighest
            )
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text(
                "${String.format("%.1f", valueRange.start)} km 达标底线",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                "${String.format("%.1f", valueRange.endInclusive)} km 上限",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

fun formatPaceSec(sec: Int): String {
    val clamped = sec.coerceIn(AppConfig.MIN_PACE_SEC, AppConfig.MAX_PACE_SEC)
    return "${clamped / 60}'%02d\"".format(clamped % 60)
}

private fun paceSpeedRatio(sec: Int): Float {
    return ((AppConfig.MAX_PACE_SEC - sec).toFloat() / (AppConfig.MAX_PACE_SEC - AppConfig.MIN_PACE_SEC).toFloat())
        .coerceIn(0f, 1f)
}

/** 淡蓝（慢）→ 交大蓝 → 深蓝（快），深浅主题下均保持清晰对比。 */
private fun paceColorForRatio(ratio: Float, darkTheme: Boolean): Color {
    val lightBlue = if (darkTheme) Color(0xFF9ED4FF) else Color(0xFF89B4F8)
    val primaryBlue = if (darkTheme) Color(0xFF56A8EE) else Color(0xFF2B5EA7)
    val deepBlue = if (darkTheme) Color(0xFF2277CA) else Color(0xFF123E82)
    return if (ratio <= 0.5f) {
        lerp(lightBlue, primaryBlue, (ratio / 0.5f).coerceIn(0f, 1f))
    } else {
        lerp(primaryBlue, deepBlue, ((ratio - 0.5f) / 0.5f).coerceIn(0f, 1f))
    }
}

private fun paceZoneLabel(paceMinSec: Int, paceMaxSec: Int): String {
    val avg = (paceMinSec + paceMaxSec) / 2
    return when {
        avg <= 230 -> "竞速冲刺"
        avg <= 290 -> "节奏进阶"
        avg <= 375 -> "有氧巡航"
        else -> "轻松慢跑"
    }
}

/** 动态配速区间双滑块（3'00"–9'00"/km，中性底衬 + 渐变轨道）。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PaceRangeSlider(
    paceMinSec: Int,
    paceMaxSec: Int,
    distanceKm: Double,
    enabled: Boolean,
    onPaceRangeChange: (Int, Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val darkTheme = isSystemInDarkTheme()
    val leftRatio = paceSpeedRatio(paceMaxSec)
    val rightRatio = paceSpeedRatio(paceMinSec)
    val slowColor = paceColorForRatio(leftRatio, darkTheme)
    val midColor = paceColorForRatio((leftRatio + rightRatio) / 2f, darkTheme)
    val fastColor = paceColorForRatio(rightRatio, darkTheme)
    val zone = paceZoneLabel(paceMinSec, paceMaxSec)
    val estMin = (distanceKm * paceMinSec / 60.0).roundToInt().coerceAtLeast(1)
    val estMax = (distanceKm * paceMaxSec / 60.0).roundToInt().coerceAtLeast(estMin)
    val durationText = if (estMin == estMax) "约 ${estMin} 分钟" else "约 ${estMin}–${estMax} 分钟"

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                Icons.Outlined.Speed,
                contentDescription = null,
                modifier = Modifier.size(18.dp),
                tint = MaterialTheme.colorScheme.primary
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text("动态配速", style = MaterialTheme.typography.titleSmall)
            Spacer(modifier = Modifier.width(8.dp))
            StatusPill(text = zone, color = MaterialTheme.colorScheme.primary)
            Spacer(modifier = Modifier.weight(1f))
            Text(
                text = "${formatPaceSec(paceMinSec)}–${formatPaceSec(paceMaxSec)} /km",
                style = MaterialTheme.typography.titleSmall,
                fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary
            )
        }

        val rangeMinSpan = 15f / (AppConfig.MAX_PACE_SEC - AppConfig.MIN_PACE_SEC).toFloat()
        Box(modifier = Modifier.fillMaxWidth()) {
            val inactiveTrack = MaterialTheme.colorScheme.surfaceContainerHighest
            Canvas(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(8.dp)
                    .align(Alignment.Center)
            ) {
                val radius = CornerRadius(size.height / 2f, size.height / 2f)
                drawRoundRect(color = inactiveTrack, cornerRadius = radius)
                val startX = size.width * leftRatio
                val activeW = (size.width * (rightRatio - leftRatio)).coerceAtLeast(0f)
                if (activeW > 0f) {
                    drawRoundRect(
                        brush = Brush.horizontalGradient(
                            colors = listOf(slowColor, midColor, fastColor),
                            startX = startX,
                            endX = startX + activeW
                        ),
                        topLeft = Offset(startX, 0f),
                        size = Size(activeW, size.height),
                        cornerRadius = radius
                    )
                }
            }
            RangeSlider(
                value = leftRatio..rightRatio,
                onValueChange = { range ->
                    var startR = range.start.coerceIn(0f, 1f)
                    var endR = range.endInclusive.coerceIn(0f, 1f)
                    if (endR - startR < rangeMinSpan) {
                        endR = (startR + rangeMinSpan).coerceAtMost(1f)
                        startR = (endR - rangeMinSpan).coerceAtLeast(0f)
                    }
                    val nextMax = ((AppConfig.MAX_PACE_SEC - startR * (AppConfig.MAX_PACE_SEC - AppConfig.MIN_PACE_SEC)) / 5f).roundToInt() * 5
                    val nextMin = ((AppConfig.MAX_PACE_SEC - endR * (AppConfig.MAX_PACE_SEC - AppConfig.MIN_PACE_SEC)) / 5f).roundToInt() * 5
                    val clampedMin = nextMin.coerceIn(AppConfig.MIN_PACE_SEC, AppConfig.MAX_PACE_SEC - 15)
                    val clampedMax = nextMax.coerceIn(clampedMin + 15, AppConfig.MAX_PACE_SEC)
                    onPaceRangeChange(clampedMin, clampedMax)
                },
                valueRange = 0f..1f,
                enabled = enabled,
                colors = SliderDefaults.colors(
                    thumbColor = MaterialTheme.colorScheme.primary,
                    activeTrackColor = Color.Transparent,
                    inactiveTrackColor = Color.Transparent,
                    disabledActiveTrackColor = Color.Transparent,
                    disabledInactiveTrackColor = Color.Transparent
                )
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "9'00\" 慢",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Spacer(modifier = Modifier.weight(1f))
            Text(
                "$durationText · 后程缓降防掉区",
                style = MaterialTheme.typography.labelSmall,
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Spacer(modifier = Modifier.weight(1f))
            Text(
                "3'00\" 快",
                style = MaterialTheme.typography.labelSmall,
                fontWeight = FontWeight.Medium,
                color = MaterialTheme.colorScheme.primary
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MenuDropdown(
    value: String,
    options: List<MenuOption>,
    onSelect: (MenuOption) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    trailingContent: @Composable (() -> Unit)? = null
) {
    var expanded by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(
        expanded = expanded,
        onExpandedChange = { expanded = it }
    ) {
        OutlinedTextField(
            value = value,
            onValueChange = {},
            readOnly = true,
            singleLine = true,
            label = label?.let { { Text(it) } },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = expanded) },
            modifier = Modifier
                .menuAnchor(MenuAnchorType.PrimaryNotEditable, enabled = true)
                .then(modifier),
            shape = RoundedCornerShape(14.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedBorderColor = MaterialTheme.colorScheme.primary,
                unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant,
                focusedLabelColor = MaterialTheme.colorScheme.primary
            )
        )
        ExposedDropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false }
        ) {
            options.forEach { option ->
                DropdownMenuItem(
                    text = {
                        Column {
                            Text(option.title, fontWeight = if (option.selected) FontWeight.Bold else FontWeight.Normal)
                            if (option.subtitle != null) {
                                Text(
                                    option.subtitle,
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    },
                    onClick = {
                        onSelect(option)
                        expanded = false
                    }
                )
            }
            if (trailingContent != null) {
                HorizontalDivider()
                trailingContent()
            }
        }
    }
}

class MenuOption(
    val key: String,
    val title: String,
    val subtitle: String? = null,
    val selected: Boolean = false
)
