package io.github.janhurn9400.flyeq.widget

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.layout.ContentScale
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.action.actionStartActivity
import androidx.glance.appwidget.action.actionStartService
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import io.github.janhurn9400.flyeq.MainActivity
import io.github.janhurn9400.flyeq.R

/**
 * Home screen widget: battery and the playing EQ with its curve. Small: arrows step through the user's own EQs.
 * Wide: a button for each of up to four of them. Mirror of the iOS home screen widget.
 */
class FlyEQWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(SMALL, WIDE))

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val flow = WidgetState.flow(context)
        provideContent {
            // Read in the composition: a running widget session recomposes when the app saves a new state.
            val state by flow.collectAsState()
            val curve = remember(state.curve) { curveBitmap(state.curve) }
            GlanceTheme { Content(state, curve) }
        }
    }

    /** Shown in the widget picker (Android 15+). */
    override suspend fun providePreview(context: Context, widgetCategory: Int) {
        val sample = WidgetSnapshot(
            items = listOf("a" to "Podcast", "b" to "Bass-Boost"), activeID = "a", activeName = "Podcast",
            curve = WidgetSnapshot.frequencies.map { f -> (3 * kotlin.math.exp(-kotlin.math.ln(f / 2500).let { it * it } / 0.8) + 1).toFloat() },
            connected = true, left = io.github.janhurn9400.flyeq.race.Level(82, false),
            right = io.github.janhurn9400.flyeq.race.Level(85, false), case = io.github.janhurn9400.flyeq.race.Level(60, false),
        )
        val curve = curveBitmap(sample.curve)
        provideContent { GlanceTheme { Content(sample, curve) } }
    }

    companion object {
        val SMALL = DpSize(120.dp, 120.dp)
        val WIDE = DpSize(250.dp, 120.dp)
    }
}

class FlyEQWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = FlyEQWidget()
}

@Composable
private fun Content(state: WidgetSnapshot, curve: Bitmap) {
    val context = LocalContext.current
    // Without the Bluetooth permission every tap opens the app, which asks for it.
    val canAct = BudsActionService.hasBluetoothPermission(context)
    val wide = LocalSize.current.width >= FlyEQWidget.WIDE.width
    Row(
        GlanceModifier.fillMaxSize().appWidgetBackground().background(GlanceTheme.colors.widgetBackground)
            .cornerRadius(20.dp).padding(14.dp).clickable(actionStartActivity<MainActivity>()),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
            Header(state, wide)
            Spacer(GlanceModifier.height(8.dp))
            Text(
                state.activeName ?: context.getString(if (state.items.isEmpty()) R.string.widget_no_eqs else R.string.widget_no_eq),
                maxLines = 1,
                style = TextStyle(color = GlanceTheme.colors.onSurface, fontSize = 16.sp, fontWeight = FontWeight.Bold),
            )
            Image(
                ImageProvider(curve), contentDescription = null,
                colorFilter = ColorFilter.tint(GlanceTheme.colors.primary),
                contentScale = ContentScale.FillBounds,
                modifier = GlanceModifier.fillMaxWidth().defaultWeight().padding(vertical = 6.dp),
            )
            if (!wide && state.items.size > 1) Arrows(state, canAct)
        }
        if (wide && state.items.isNotEmpty()) {
            Spacer(GlanceModifier.width(12.dp))
            Column(GlanceModifier.width(110.dp).fillMaxHeight(), verticalAlignment = Alignment.CenterVertically) {
                for ((i, item) in window(state).withIndex()) {
                    if (i > 0) Spacer(GlanceModifier.height(4.dp))
                    Chip(item.second, active = item.first == state.activeID,
                        action = if (!canAct) actionStartActivity<MainActivity>()
                        else service(context, BudsActionService.ACTION_EQ_SELECT, item.first) {
                            putExtra(BudsActionService.EXTRA_ID, item.first)
                        })
                }
            }
        }
    }
}

@Composable
private fun Header(state: WidgetSnapshot, wide: Boolean) {
    val context = LocalContext.current
    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Image(ImageProvider(R.drawable.ic_flyeq_glyph), contentDescription = null,
            colorFilter = ColorFilter.tint(GlanceTheme.colors.primary), modifier = GlanceModifier.size(16.dp))
        Spacer(GlanceModifier.width(6.dp))
        val text = if (state.left == null && state.right == null) context.getString(R.string.widget_not_connected)
        else if (wide) "L ${state.left.text()} · R ${state.right.text()}" +
            (state.case?.takeIf { it.percent in 0..100 }?.let { " · ${context.getString(R.string.battery_case)} ${it.text()}" } ?: "")
        else "L ${state.left.text()} · R ${state.right.text()}"
        Text(text, maxLines = 1, style = TextStyle(
            color = if (state.connected) GlanceTheme.colors.onSurfaceVariant else GlanceTheme.colors.outline, fontSize = 11.sp))
    }
}

@Composable
private fun Arrows(state: WidgetSnapshot, canAct: Boolean) {
    val context = LocalContext.current
    fun step(offset: Int): Action = if (!canAct) actionStartActivity<MainActivity>()
    else service(context, BudsActionService.ACTION_EQ_STEP, "$offset") { putExtra(BudsActionService.EXTRA_OFFSET, offset) }
    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        ArrowButton(R.drawable.ic_chevron_left, R.string.widget_previous, step(-1))
        Spacer(GlanceModifier.defaultWeight())
        val index = state.items.indexOfFirst { it.first == state.activeID }
        Text(if (index >= 0) "${index + 1}/${state.items.size}" else "–/${state.items.size}",
            style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 12.sp))
        Spacer(GlanceModifier.defaultWeight())
        ArrowButton(R.drawable.ic_chevron_right, R.string.widget_next, step(1))
    }
}

@Composable
private fun ArrowButton(icon: Int, description: Int, action: Action) {
    Box(
        GlanceModifier.size(36.dp).cornerRadius(18.dp).background(GlanceTheme.colors.secondaryContainer).clickable(action),
        contentAlignment = Alignment.Center,
    ) {
        Image(ImageProvider(icon), contentDescription = LocalContext.current.getString(description),
            colorFilter = ColorFilter.tint(GlanceTheme.colors.onSecondaryContainer), modifier = GlanceModifier.size(20.dp))
    }
}

@Composable
private fun Chip(name: String, active: Boolean, action: Action) {
    Box(
        GlanceModifier.fillMaxWidth().height(28.dp).cornerRadius(14.dp)
            .background(if (active) GlanceTheme.colors.primary else GlanceTheme.colors.secondaryContainer)
            .clickable(action).padding(horizontal = 10.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Text(name, maxLines = 1, style = TextStyle(
            color = if (active) GlanceTheme.colors.onPrimary else GlanceTheme.colors.onSecondaryContainer,
            fontSize = 12.sp, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium))
    }
}

/** Up to four of the user's EQs, a window that contains the playing one. */
private fun window(state: WidgetSnapshot): List<Pair<String, String>> {
    val all = state.items
    if (all.size <= 4) return all
    val i = all.indexOfFirst { it.first == state.activeID }.coerceAtLeast(0)
    val from = (i - 1).coerceIn(0, all.size - 4)
    return all.subList(from, from + 4)
}

/** A tap that runs a [BudsActionService] action (a distinct URI per button, so the system keeps them apart). */
private fun service(context: Context, action: String, key: String, extras: Intent.() -> Unit): Action =
    actionStartService(
        BudsActionService.intent(context, action).setData(Uri.parse("flyeq-widget://$action/$key")).apply(extras),
        isForegroundService = true,
    )

/** The curve as a white line on a transparent bitmap (tinted by the widget); a flat line when there is none. */
private fun curveBitmap(curve: List<Float>): Bitmap {
    val w = 480
    val h = 96
    val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val zero = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x55FFFFFF; strokeWidth = 2f }
    canvas.drawLine(0f, h / 2f, w.toFloat(), h / 2f, zero)
    if (curve.size < 2) return bitmap
    val span = curve.span()
    val pad = 6f
    val path = Path()
    curve.forEachIndexed { i, db ->
        val x = pad + (w - 2 * pad) * i / (curve.size - 1)
        val y = h / 2f - (db / span) * (h / 2f - pad)
        if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
    }
    canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0xFFFFFFFF.toInt(); style = Paint.Style.STROKE; strokeWidth = 5f
        strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
    })
    return bitmap
}
