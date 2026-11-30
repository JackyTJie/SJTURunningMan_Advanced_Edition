package com.sjtu.runner.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.RangeSlider
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sjtu.runner.config.AppConfig
import com.sjtu.runner.ui.theme.LocalAppColors
import kotlin.math.roundToInt

/** 横向可换行的快捷选项，替代旧版下拉框。 */
@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
fun ChoiceChips(
    options: List<String>,
    selected: String,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    maxItemsInEachRow: Int = 4
) {
    FlowRow(
        modifier = modifier.fillMaxWidth(),
        maxItemsInEachRow = maxItemsInEachRow,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        options.forEach { option ->
            FilterChip(
                selected = option == selected,
                onClick = { onSelect(option) },
                label = { Text(option) },
                shape = SectionShape,
                border = FilterChipDefaults.filterChipBorder(
                    enabled = true,
                    selected = option == selected,
                    borderColor = MaterialTheme.colorScheme.outlineVariant,
                    selectedBorderColor = MaterialTheme.colorScheme.primary
                )
            )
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
    maxLength: Int = 3
) {
    OutlinedTextField(
        value = value,
        onValueChange = { onValueChange(it.filter(Char::isDigit).take(maxLength)) },
        modifier = modifier.width(width),
        label = label?.let { { Text(it) } },
        singleLine = true,
        shape = SectionShape,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
        textStyle = LocalTextStyle.current.copy(fontWeight = FontWeight.Medium),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = MaterialTheme.colorScheme.primary,
            unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant,
            focusedLabelColor = MaterialTheme.colorScheme.primary
        )
    )
}

/** HH:MM:SS 三段时间输入，与电脑版格式一致。 */
@Composable
fun TimeField(
    hour: Int,
    minute: Int,
    second: Int,
    onChange: (Int, Int, Int) -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        NumberField(
            value = "%02d".format(hour),
            onValueChange = { onChange(it.toIntOrNull()?.coerceIn(0, 23) ?: hour, minute, second) },
            width = 62.dp,
            label = "时",
            maxLength = 2
        )
        TimeSeparator()
        NumberField(
            value = "%02d".format(minute),
            onValueChange = { onChange(hour, it.toIntOrNull()?.coerceIn(0, 59) ?: minute, second) },
            width = 62.dp,
            label = "分",
            maxLength = 2
        )
        TimeSeparator()
        NumberField(
            value = "%02d".format(second),
            onValueChange = { onChange(hour, minute, it.toIntOrNull()?.coerceIn(0, 59) ?: second) },
            width = 62.dp,
            label = "秒",
            maxLength = 2
        )
    }
}

@Composable
private fun TimeSeparator() {
    Text(
        ":",
        style = MaterialTheme.typography.titleMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
}

@Composable
fun DistanceSlider(
    distanceKm: Double,
    onDistanceChange: (Double) -> Unit,
    valueRange: ClosedFloatingPointRange<Float>,
    modifier: Modifier = Modifier
) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = LocalAppColors.current.cardLow,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
    ) {
        Column(modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = "%.2f".format(distanceKm),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary
                )
                Text(
                    " km",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    "${String.format("%.1f", valueRange.start)}–${String.format("%.1f", valueRange.endInclusive)} km",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Slider(
                value = distanceKm.toFloat().coerceIn(valueRange.start, valueRange.endInclusive),
                onValueChange = { onDistanceChange((it * 10).roundToInt() / 10.0) },
                valueRange = valueRange,
                steps = (((valueRange.endInclusive - valueRange.start) * 10).toInt() - 1).coerceAtLeast(0),
                colors = SliderDefaults.colors(
                    thumbColor = MaterialTheme.colorScheme.primary,
                    activeTrackColor = MaterialTheme.colorScheme.primary,
                    inactiveTrackColor = MaterialTheme.colorScheme.surfaceVariant
                )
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

/** 淡蓝（慢）→ 交大蓝 → 深蓝（快），与主色调保持一致。 */
private fun paceColorForRatio(ratio: Float): Color {
    val lightBlue = Color(0xFF89B4F8)
    val primaryBlue = Color(0xFF2B5EA7)
    val deepBlue = Color(0xFF123E82)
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

/** 动态配速区间双滑块（3'00"–9'00"/km，中性底衬 + 淡蓝→深蓝渐变轨道）。 */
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
    val leftRatio = paceSpeedRatio(paceMaxSec)
    val rightRatio = paceSpeedRatio(paceMinSec)
    val slowColor = paceColorForRatio(leftRatio)
    val midColor = paceColorForRatio((leftRatio + rightRatio) / 2f)
    val fastColor = paceColorForRatio(rightRatio)
    val zone = paceZoneLabel(paceMinSec, paceMaxSec)
    val estMin = (distanceKm * paceMinSec / 60.0).roundToInt().coerceAtLeast(1)
    val estMax = (distanceKm * paceMaxSec / 60.0).roundToInt().coerceAtLeast(estMin)
    val durationText = if (estMin == estMax) "约 ${estMin} 分钟" else "约 ${estMin}–${estMax} 分钟"

    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = LocalAppColors.current.cardLow,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("动态配速", style = MaterialTheme.typography.titleSmall)
                Spacer(modifier = Modifier.width(8.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(99.dp))
                        .background(MaterialTheme.colorScheme.primaryContainer)
                        .padding(horizontal = 8.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = zone,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onPrimaryContainer
                    )
                }
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    text = "${formatPaceSec(paceMinSec)}–${formatPaceSec(paceMaxSec)} /km",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary
                )
            }

            val rangeMinSpan = 15f / (AppConfig.MAX_PACE_SEC - AppConfig.MIN_PACE_SEC).toFloat()
            Box(modifier = Modifier.fillMaxWidth()) {
                val inactiveTrack = MaterialTheme.colorScheme.surfaceVariant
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
                modifier = Modifier.fillMaxWidth(),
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
            shape = SectionShape,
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
