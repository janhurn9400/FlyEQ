package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Timeline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.Battery
import io.github.janhurn9400.flyeq.race.BatteryHistory
import io.github.janhurn9400.flyeq.race.BatterySample
import io.github.janhurn9400.flyeq.race.NoiseControl
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.text.DateFormat
import java.util.Date
import kotlin.math.roundToInt

/** What the battery log says, computed off the main thread (the analysis walks every sample). */
class BatterySummary(h: BatteryHistory, battery: Battery?, noise: NoiseControl?, headphones: Boolean) {
    var remaining: Double? = null
    /** The remaining time is for the current noise mode (false: across all modes, not enough in this one yet). */
    var modeSpecific = false
    var limitingSide: BatteryHistory.Side? = null
    val fullCharge = mutableMapOf<BatteryHistory.Side, Double?>()
    val health = mutableMapOf<BatteryHistory.Side, Double?>()
    val weekly = mutableMapOf<BatteryHistory.Side, List<BatteryHistory.Week>>()
    val cycles = mutableMapOf<BatteryHistory.Side, Double>()
    val firstSample: Double? = h.samples.firstOrNull()?.time
    val measuredPercent: Int

    init {
        val sides = sides(headphones)
        val left = battery?.left?.takeIf { !it.charging }?.percent
        val right = battery?.right?.takeIf { !it.charging }?.percent
        for ((side, level) in listOf(BatteryHistory.Side.LEFT to left, BatteryHistory.Side.RIGHT to right)) {
            if (side !in sides || level == null || level <= 0) continue
            val r = h.rate(side, noise?.raw) ?: continue
            val t = level * r.minutesPerPercent * 60
            if (remaining == null || t < remaining!!) {
                remaining = t
                limitingSide = side
                modeSpecific = r.modeSpecific
            }
        }
        for (side in sides) {
            fullCharge[side] = h.fullCharge(side)
            health[side] = h.healthChange(side)
            weekly[side] = h.weeklyFullCharge(side)
        }
        for (side in if (headphones) sides else BatteryHistory.Side.entries) cycles[side] = h.chargeCycles(side)
        measuredPercent = sides.maxOf { side -> h.drains(side).sumOf { it.percent } }
    }

    companion object {
        /** Over-ear headphones have one battery, reported in the right slot (see `BatteryRow`). */
        fun sides(headphones: Boolean) =
            if (headphones) listOf(BatteryHistory.Side.RIGHT) else listOf(BatteryHistory.Side.LEFT, BatteryHistory.Side.RIGHT)
    }

    /** A noticeably weaker side: the shorter full charge is at least 15 % below the longer one. */
    val imbalance: Pair<BatteryHistory.Side, Double>?
        get() {
            val l = fullCharge[BatteryHistory.Side.LEFT] ?: return null
            val r = fullCharge[BatteryHistory.Side.RIGHT] ?: return null
            if (maxOf(l, r) <= 0) return null
            val by = 1 - minOf(l, r) / maxOf(l, r)
            return if (by >= 0.15) (if (l < r) BatteryHistory.Side.LEFT else BatteryHistory.Side.RIGHT) to by else null
        }
}

@Composable
private fun rememberSummary(model: AppModel): BatterySummary? {
    val history by model.batteryLog.history.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val battery = buds.battery
    val noise = buds.noiseControl
    val picked by model.cloneModels.collectAsStateWithLifecycle()
    val headphones = remember(picked, buds.chip, buds.deviceInfo, history) { model.isHeadphones() }
    val summary by produceState<BatterySummary?>(null, history, battery, noise, headphones) {
        value = withContext(Dispatchers.Default) { BatterySummary(history, battery, noise, headphones) }
    }
    return summary
}

/** Rounded to 5 minutes: more would be false precision. */
@Composable
fun batteryDuration(seconds: Double): String {
    val minutes = ((seconds / 60 / 5).roundToInt() * 5)
    val h = minutes / 60
    val m = minutes % 60
    return when {
        h == 0 -> stringResource(R.string.duration_minutes, m)
        m == 0 -> stringResource(R.string.duration_hours, h)
        else -> stringResource(R.string.duration_hours_minutes, h, m)
    }
}

/** The row under the battery gauges on the overview: the time left, leading to the battery page. */
@Composable
fun BatteryRemainingRow(model: AppModel, onOpen: () -> Unit) {
    val summary = rememberSummary(model)
    ListItem(
        onClick = onOpen,
        leadingContent = { Icon(Icons.Rounded.Timeline, null) },
        trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
        colors = transparentItem(),
    ) {
        Text(summary?.remaining?.let { stringResource(R.string.battery_about_left, batteryDuration(it)) }
            ?: stringResource(R.string.battery_history))
    }
}

private enum class ChartRange(val seconds: Double, val title: Int) {
    DAY(24 * 3600.0, R.string.range_24h), WEEK(7 * 24 * 3600.0, R.string.range_7d), MONTH(30 * 24 * 3600.0, R.string.range_30d)
}

private val rightColor = Color(0xFF9E6BF2)

/** The battery page: time left, the log as a chart, how long a full charge lasts and whether that changes. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BatteryScreen(model: AppModel, onBack: () -> Unit) {
    val history by model.batteryLog.history.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val summary = rememberSummary(model)
    val headphones = model.isHeadphones()
    val sides = BatterySummary.sides(headphones)
    var range by rememberSaveable { mutableIntStateOf(0) }
    var confirmClear by remember { mutableStateOf(false) }
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    Scaffold(Modifier.nestedScroll(scroll.nestedScrollConnection), containerColor = Color.Transparent,
        topBar = { BackTopBar(stringResource(R.string.section_battery), onBack, scroll) }) { padding ->
        LazyColumn(
            contentPadding = PaddingValues(16.dp, padding.calculateTopPadding() + 4.dp, 16.dp, padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            item {
                Section(stringResource(R.string.battery_time_left)) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        val remaining = summary?.remaining
                        if (remaining != null) {
                            Text(batteryDuration(remaining), style = MaterialTheme.typography.headlineMedium)
                            val runsOut = stringResource(if (headphones) R.string.battery_runs_out else if (summary.limitingSide == BatteryHistory.Side.LEFT)
                                R.string.battery_left_runs_out else R.string.battery_right_runs_out)
                            val noise = buds.noiseControl
                            Text(
                                if (summary.modeSpecific && noise != null)
                                    stringResource(R.string.battery_until_mode, stringResource(noise.title()), runsOut)
                                else stringResource(R.string.battery_until_all, runsOut),
                                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        } else {
                            Text(stringResource(R.string.battery_learning), style = MaterialTheme.typography.titleMedium)
                            Text(stringResource(R.string.battery_learning_detail, BatteryHistory.MIN_PERCENT, summary?.measuredPercent ?: 0),
                                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
            item {
                Section(stringResource(R.string.battery_history_section)) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                            ChartRange.entries.forEachIndexed { i, r ->
                                SegmentedButton(range == i, { range = i }, SegmentedButtonDefaults.itemShape(i, ChartRange.entries.size)) {
                                    Text(stringResource(r.title))
                                }
                            }
                        }
                        val now = System.currentTimeMillis() / 1000.0
                        val since = now - ChartRange.entries[range].seconds
                        val points = remember(history, range) { history.chartSamples(since) }
                        if (points.isEmpty()) {
                            Text(stringResource(R.string.battery_no_readings), color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(vertical = 40.dp).align(Alignment.CenterHorizontally))
                        } else {
                            LevelChart(points, since, now, headphones)
                            if (!headphones) Legend(listOf(stringResource(R.string.battery_left) to MaterialTheme.colorScheme.primary,
                                stringResource(R.string.battery_right) to rightColor,
                                stringResource(R.string.battery_case) to MaterialTheme.colorScheme.outline))
                        }
                    }
                }
                Text(stringResource(R.string.battery_history_footer), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = 4.dp, top = 6.dp, end = 4.dp))
            }
            item {
                Section(stringResource(R.string.battery_full_charge)) {
                    Column {
                        for (side in sides) {
                            val hours = summary?.fullCharge?.get(side)
                            val health = summary?.health?.get(side)
                            ListItem(
                                colors = transparentItem(),
                                // Compared with the first week FlyEQ measured, not with new earbuds: the date says which.
                                supportingContent = health?.let { change ->
                                    val since = summary?.weekly?.get(side)?.firstOrNull()?.time ?: return@let null
                                    @Composable {
                                        val p = (kotlin.math.abs(change) * 100).roundToInt()
                                        val week = android.text.format.DateFormat.format(
                                            android.text.format.DateFormat.getBestDateTimePattern(java.util.Locale.getDefault(), "dMMM"),
                                            (since * 1000).toLong()).toString()
                                        Text(when {
                                            p < 3 -> stringResource(R.string.battery_unchanged, week)
                                            change < 0 -> stringResource(R.string.battery_less_than_first, p, week)
                                            else -> stringResource(R.string.battery_more_than_first, p, week)
                                        })
                                    }
                                },
                                trailingContent = {
                                    Text(hours?.let { batteryDuration(it * 3600) } ?: stringResource(R.string.battery_not_yet),
                                        style = MaterialTheme.typography.bodyLarge)
                                },
                            ) { Text(stringResource(if (headphones) R.string.battery_headphones
                                else if (side == BatteryHistory.Side.LEFT) R.string.battery_left else R.string.battery_right)) }
                        }
                        val weekly = summary?.weekly.orEmpty()
                        if (weekly.values.any { it.size >= 2 }) {
                            WeeklyChart(weekly[BatteryHistory.Side.LEFT].orEmpty(), weekly[BatteryHistory.Side.RIGHT].orEmpty(),
                                headphones, Modifier.padding(16.dp))
                        }
                        summary?.imbalance?.let { (weaker, by) ->
                            val p = (by * 100).roundToInt()
                            Text(stringResource(if (weaker == BatteryHistory.Side.LEFT) R.string.battery_left_weaker else R.string.battery_right_weaker, p),
                                color = AppColor.warn, style = MaterialTheme.typography.bodyMedium,
                                modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp))
                        }
                    }
                }
                Text(stringResource(R.string.battery_full_charge_footer), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = 4.dp, top = 6.dp, end = 4.dp))
            }
            item {
                Section(stringResource(R.string.battery_cycles)) {
                    Column {
                        for (side in if (headphones) sides else BatteryHistory.Side.entries) {
                            val name = stringResource(if (headphones) R.string.battery_headphones else when (side) {
                                BatteryHistory.Side.LEFT -> R.string.battery_left
                                BatteryHistory.Side.RIGHT -> R.string.battery_right
                                BatteryHistory.Side.CASE -> R.string.battery_case
                            })
                            ListItem(colors = transparentItem(), trailingContent = {
                                Text("%.1f".format(summary?.cycles?.get(side) ?: 0.0), style = MaterialTheme.typography.bodyLarge)
                            }) { Text(name) }
                        }
                    }
                }
                summary?.firstSample?.let {
                    Text(stringResource(R.string.battery_cycles_footer, DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date((it * 1000).toLong()))),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 4.dp, top = 6.dp, end = 4.dp))
                }
            }
            if (history.samples.isNotEmpty()) item {
                Section(null) {
                    ListItem(onClick = { confirmClear = true }, colors = transparentItem()) {
                        Text(stringResource(R.string.battery_delete), color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
    }
    if (confirmClear) {
        AlertDialog(
            onDismissRequest = { confirmClear = false },
            title = { Text(stringResource(R.string.battery_delete_title)) },
            text = { Text(stringResource(R.string.battery_delete_detail)) },
            confirmButton = {
                TextButton({ model.batteryLog.clear(); confirmClear = false }) {
                    Text(stringResource(R.string.delete), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton({ confirmClear = false }) { Text(stringResource(android.R.string.cancel)) } },
        )
    }
}

@Composable
private fun Legend(items: List<Pair<String, Color>>) {
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        for ((name, color) in items) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Surface(shape = CircleShape, color = color, modifier = Modifier.size(8.dp)) {}
                Text(name, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/** Left, right and case over the chosen range; a gap in the log breaks the line. */
@Composable
private fun LevelChart(points: List<BatterySample>, since: Double, now: Double, headphones: Boolean) {
    val left = MaterialTheme.colorScheme.primary
    val case = MaterialTheme.colorScheme.outline
    val grid = MaterialTheme.colorScheme.outlineVariant
    Canvas(Modifier.fillMaxWidth().height(180.dp)) {
        val span = (now - since).coerceAtLeast(1.0)
        fun x(t: Double) = ((t - since) / span * size.width).toFloat()
        fun y(level: Int) = size.height * (1 - level / 100f)
        for (l in listOf(0, 50, 100)) drawLine(grid, Offset(0f, y(l)), Offset(size.width, y(l)), 1.dp.toPx())
        for ((side, color) in if (headphones) listOf(BatteryHistory.Side.RIGHT to left)
            else listOf(BatteryHistory.Side.CASE to case, BatteryHistory.Side.RIGHT to rightColor, BatteryHistory.Side.LEFT to left)) {
            val path = Path()
            var last: Double? = null
            for (p in points) {
                val level = p.level(side)
                if (level == null) { last = null; continue }
                if (last == null || p.time - last > BatteryHistory.MAX_GAP * 2) path.moveTo(x(p.time), y(level))
                else path.lineTo(x(p.time), y(level))
                last = p.time
            }
            drawPath(path, color, style = Stroke(
                width = if (side == BatteryHistory.Side.CASE) 1.5.dp.toPx() else 2.dp.toPx(),
                pathEffect = if (side == BatteryHistory.Side.CASE) PathEffect.dashPathEffect(floatArrayOf(8f, 8f)) else null,
            ))
        }
    }
}

/** A full charge per measured week: a falling line is a battery that holds less. */
@Composable
private fun WeeklyChart(left: List<BatteryHistory.Week>, right: List<BatteryHistory.Week>, headphones: Boolean, modifier: Modifier) {
    val leftColor = MaterialTheme.colorScheme.primary
    val grid = MaterialTheme.colorScheme.outlineVariant
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Canvas(Modifier.fillMaxWidth().height(120.dp)) {
            val all = left + right
            val t0 = all.minOf { it.time }
            val t1 = all.maxOf { it.time }.coerceAtLeast(t0 + 1)
            val top = all.maxOf { it.hours } * 1.15
            fun x(t: Double) = ((t - t0) / (t1 - t0) * size.width).toFloat()
            fun y(h: Double) = (size.height * (1 - h / top)).toFloat()
            drawLine(grid, Offset(0f, size.height), Offset(size.width, size.height), 1.dp.toPx())
            for ((weeks, color) in listOf(right to if (headphones) leftColor else rightColor, left to leftColor)) {
                val path = Path()
                weeks.forEachIndexed { i, w -> if (i == 0) path.moveTo(x(w.time), y(w.hours)) else path.lineTo(x(w.time), y(w.hours)) }
                drawPath(path, color, style = Stroke(2.dp.toPx()))
                for (w in weeks) drawCircle(color, 3.dp.toPx(), Offset(x(w.time), y(w.hours)))
            }
        }
        Spacer(Modifier.height(2.dp))
        if (!headphones) Legend(listOf(stringResource(R.string.battery_left) to leftColor, stringResource(R.string.battery_right) to rightColor))
    }
}
