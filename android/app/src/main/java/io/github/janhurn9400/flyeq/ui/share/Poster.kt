package io.github.janhurn9400.flyeq.ui.share

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.createFontFamilyResolver
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.sp
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.SharedPreset
import io.github.janhurn9400.flyeq.race.displayBands
import java.io.ByteArrayOutputStream

/** English labels for everything that leaves the app (the image), since presets are shared internationally. */
val SharedPreset.posterModeTitle: String
    get() = when (val c = curve) {
        is SharedPreset.Curve.Basic -> "Basic"
        is SharedPreset.Curve.Graphic -> "10-Band"
        is SharedPreset.Curve.Parametric -> "Parametric · ${c.bands.size} ${if (c.bands.size == 1) "band" else "bands"}"
    }

val SharedPreset.posterBaseTitle: String get() = base?.let(EQPreset::of)?.displayName ?: "Flat"

/** A file name without characters file managers reject. */
val SharedPreset.fileBaseName: String
    get() = name.map { if (it in "/\\:?%*|\"<>") '-' else it }.joinToString("").ifEmpty { "FlyEQ-Preset" }

/**
 * The shared image (iOS: PresetPoster): colour blobs, a frosted panel with name, curve and QR code.
 * Drawn at 400 × 640 units, exported at 3× (1200 × 1920 px).
 */
object Poster {
    const val WIDTH = 400f
    const val HEIGHT = 640f

    fun png(context: Context, preset: SharedPreset, link: String, dark: Boolean, phase: Double): ByteArray {
        val scale = 3f
        val image = ImageBitmap((WIDTH * scale).toInt(), (HEIGHT * scale).toInt())
        val density = Density(scale)
        val measurer = TextMeasurer(createFontFamilyResolver(context), density, LayoutDirection.Ltr)
        CanvasDrawScope().draw(density, LayoutDirection.Ltr, Canvas(image), Size(WIDTH * scale, HEIGHT * scale)) {
            drawPoster(preset, link, dark, phase, measurer)
        }
        return ByteArrayOutputStream().also { image.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }

    private fun DrawScope.drawPoster(preset: SharedPreset, link: String, dark: Boolean, phase: Double, measurer: TextMeasurer) {
        val u = size.width / WIDTH
        val theme = PresetTheme.at(preset.theme)
        val primary = if (dark) Color.White else Color(0xFF111118)
        val secondary = primary.copy(alpha = 0.6f)
        drawBlobs(theme, phase, dark)

        val panelX = 26 * u
        val panelW = size.width - 2 * panelX
        val inner = panelW - 48 * u
        fun measure(text: String, sizeSp: Float, weight: FontWeight, color: Color, lines: Int = 1, align: TextAlign = TextAlign.Center): TextLayoutResult =
            measurer.measure(text, TextStyle(color = color, fontSize = sizeSp.sp, fontWeight = weight, textAlign = align),
                overflow = TextOverflow.Ellipsis, maxLines = lines, constraints = Constraints.fixedWidth(inner.toInt()))

        // Name: up to two lines, shrinking to 60 % if it still does not fit.
        var nameSize = 28f
        var name = measure(preset.name, nameSize, FontWeight.Bold, primary, 2)
        while (name.hasVisualOverflow && nameSize > 17f) { nameSize -= 1f; name = measure(preset.name, nameSize, FontWeight.Bold, primary, 2) }
        val subtitle = measure(listOfNotNull("Base: ${preset.posterBaseTitle}", preset.author).joinToString(" · "), 13f, FontWeight.Medium, secondary)
        val hint = measure("Scan with your camera to open it in FlyEQ", 11f, FontWeight.Medium, secondary)
        val gap = 14 * u
        val content = 22 * u + gap + name.size.height + gap + subtitle.size.height + gap + 56 * u + gap + 210 * u + gap + hint.size.height
        val panelH = content + 48 * u
        val panelY = (size.height - panelH) / 2

        drawRoundRect(if (dark) Color.White.copy(alpha = 0.09f) else Color.White.copy(alpha = 0.5f), Offset(panelX, panelY), Size(panelW, panelH), CornerRadius(32 * u))
        drawRoundRect(Color.White.copy(alpha = if (dark) 0.18f else 0.7f), Offset(panelX, panelY), Size(panelW, panelH), CornerRadius(32 * u), style = Stroke(1 * u))

        val left = panelX + 24 * u
        var y = panelY + 24 * u
        // Header: mark, "FlyEQ", the mode as a small capsule.
        drawAppMark(Offset(left, y), 22 * u)
        val brand = measure("FlyEQ", 14f, FontWeight.Bold, primary, align = TextAlign.Start)
        drawText(brand, topLeft = Offset(left + 30 * u, y + (22 * u - brand.size.height) / 2))
        val mode = measurer.measure(preset.posterModeTitle.uppercase(), TextStyle(color = primary, fontSize = 9.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.8.sp))
        val chipW = mode.size.width + 16 * u
        val chipH = mode.size.height + 8 * u
        val chipX = left + inner - chipW
        drawRoundRect(primary.copy(alpha = 0.08f), Offset(chipX, y + (22 * u - chipH) / 2), Size(chipW, chipH), CornerRadius(chipH / 2))
        drawText(mode, topLeft = Offset(chipX + 8 * u, y + (22 * u - mode.size.height) / 2))
        y += 22 * u + gap

        drawText(name, topLeft = Offset(left, y)); y += name.size.height + gap
        drawText(subtitle, topLeft = Offset(left, y)); y += subtitle.size.height + gap
        translate(left, y) {
            drawIntoCurve(Size(inner, 56 * u)) { drawPresetCurve(preset.displayBands, theme, secondary.copy(alpha = 0.4f)) }
        }
        y += 56 * u + gap

        // QR on a white plate (contrast for scanners).
        val plate = 210 * u
        val plateX = (size.width - plate) / 2
        drawRoundRect(Color.Black.copy(alpha = 0.08f), Offset(plateX, y + 4 * u), Size(plate, plate), CornerRadius(24 * u))
        drawRoundRect(Color.White, Offset(plateX, y), Size(plate, plate), CornerRadius(24 * u))
        QRMatrix.of(link)?.let { m ->
            translate(plateX + 14 * u, y + 14 * u) { drawIntoCurve(Size(plate - 28 * u, plate - 28 * u)) { drawQR(m, theme.ink) } }
        }
        y += plate + gap
        drawText(hint, topLeft = Offset(left, y))
    }

    /** Draws [block] with the draw scope's size set to [area] (the helpers size themselves from it). */
    private fun DrawScope.drawIntoCurve(area: Size, block: DrawScope.() -> Unit) {
        val scope = CanvasDrawScope()
        drawContext.canvas.let { canvas ->
            scope.draw(this, layoutDirection, canvas, area, block)
        }
    }
}
