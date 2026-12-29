package io.github.janhurn9400.flyeq.ui.share

import android.graphics.Bitmap
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.EncodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.google.zxing.qrcode.encoder.Encoder
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.PEQBand
import io.github.janhurn9400.flyeq.race.EQTextImport
import io.github.janhurn9400.flyeq.race.SharedPreset
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Colour themes of the share card: nine colours for the blobs and curve, a dark ink for QR modules. Same as iOS.
 * [plainDark] marks the plain cards without aura (themes 8 light, 9 dark); null for the colour themes.
 */
class PresetTheme(val name: Int, val colors: List<Color>, val ink: Color, val plainDark: Boolean? = null) {
    companion object {
        private fun c(vararg hex: Long) = hex.map { Color(0xFF000000 or it) }
        val all = listOf(
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_aurora, c(0x3A7BFF, 0x6A5CFF, 0x9B5CFF, 0x2EC5FF, 0x5E8BFF, 0xC55CFF, 0x29E0C0, 0x4D7CFF, 0xFF6FD8), Color(0xFF1B2A6B)),
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_sunset, c(0xFF7A59, 0xFF5E7E, 0xC94BFF, 0xFFB347, 0xFF6A6A, 0xE0509F, 0xFFD36E, 0xFF8C5A, 0xFF5E9A), Color(0xFF6B1F3A)),
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_ocean, c(0x00C6FF, 0x0072FF, 0x3A47D5, 0x00E0D3, 0x00A3FF, 0x4F6BFF, 0x5CF2C6, 0x00B4D8, 0x6A7DFF), Color(0xFF0B2E5C)),
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_lagoon, c(0x43E97B, 0x38F9D7, 0x2BC0E4, 0x8CF5A0, 0x3DD9C1, 0x45A8FF, 0xD4FC79, 0x5EE7B5, 0x4FACFE), Color(0xFF0E4A43)),
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_neon, c(0xFF2E93, 0xA933FF, 0x2E5BFF, 0xFF5EC4, 0x7B3CFF, 0x00D4FF, 0xFF8A3D, 0xD43CFF, 0x3CFFD0), Color(0xFF3A0C5E)),
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_ember, c(0xFF512F, 0xF09819, 0xFF3D6E, 0xFF7B2E, 0xFFB72E, 0xE8335E, 0xFFC93C, 0xFF6B3D, 0xC2275C), Color(0xFF5C1A0B)),
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_lavender, c(0xB79CFF, 0xE1A8FF, 0x8EC5FC, 0xC6A6FF, 0xF3B8E8, 0xA0B8FF, 0xE0C3FC, 0xB6A4FF, 0x9AD0FF), Color(0xFF3B2A73)),
            PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_forest, c(0x11998E, 0x38EF7D, 0x0F9B8E, 0x56AB2F, 0x2FCF8F, 0x1A8F7A, 0xA8E063, 0x3BB78F, 0x0BAB64), Color(0xFF0D3B2E)),
        )

        /** Plain cards: the light or dark background, the curve in the Aurora colours. */
        val plainLight = PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_light, all[0].colors, all[0].ink, plainDark = false)
        val plainDark = PresetTheme(io.github.janhurn9400.flyeq.R.string.theme_dark, all[0].colors, all[0].ink, plainDark = true)

        fun at(i: Int) = when (i) {
            SharedPreset.PLAIN_LIGHT_THEME -> plainLight
            SharedPreset.PLAIN_DARK_THEME -> plainDark
            else -> all[i.coerceIn(0, all.lastIndex)]
        }

        /** A theme from the user's aura colours. The blobs use the even slots, so these cycle through the colours. */
        fun custom(c: io.github.janhurn9400.flyeq.ui.AuraColors): PresetTheme {
            val colors = c.entries.map { it.color }
            return PresetTheme(io.github.janhurn9400.flyeq.R.string.aura_custom, List(9) { colors[(it / 2 + it % 2) % colors.size] }, Color.Black)
        }
    }
}

fun baseColor(dark: Boolean) = if (dark) Color(0xFF12121C) else Color(0xFFF2F2F7)

/** The aura behind a sheet (iOS: GlassAuraBackground): faint, under a bright or dark veil so text stays readable. */
fun DrawScope.drawVeiledBlobs(theme: PresetTheme, t: Double, dark: Boolean, base: Boolean = true, more: Float = 0f) {
    drawBlobs(theme, t, dark, base)
    if (theme.plainDark != null) return
    // The blobs reach past the content (under the navigation bar), so the veil does too; the sheet clips both.
    drawRect(if (dark) Color.Black.copy(alpha = 0.7f - more) else Color.White.copy(alpha = 0.8f - more),
        topLeft = Offset(-size.width, -size.height), size = Size(size.width * 3, size.height * 3))
}

/** Five soft colour blobs, each on its own slow Lissajous path (iOS: AuraBlobs). `t` moves them. */
fun DrawScope.drawBlobs(theme: PresetTheme, t: Double, dark: Boolean, base: Boolean = true) {
    // Plain card: only its own light or dark base, no aura.
    theme.plainDark?.let { if (base) drawRect(baseColor(it)); return }
    if (base) drawRect(baseColor(dark))
    val paths = listOf(
        doubleArrayOf(0.21, 0.17, 0.0, 1.3, 0.85), doubleArrayOf(0.16, 0.23, 2.1, 0.4, 0.7), doubleArrayOf(0.26, 0.19, 4.0, 2.6, 0.75),
        doubleArrayOf(0.18, 0.29, 5.3, 3.7, 0.6), doubleArrayOf(0.23, 0.14, 1.2, 5.1, 0.65),
    )
    // At least 1.6 × the width (the poster's shape): on a short card such as the import sheet the blobs would
    // otherwise shrink into separate spots instead of one soft wash like on the full share screen.
    val d = max(size.width * 1.6f, size.height)
    paths.forEachIndexed { i, p ->
        val color = theme.colors[(i * 2) % theme.colors.size]
        val center = Offset((size.width * (0.5 + 0.38 * sin(t * p[0] + p[2]))).toFloat(), (size.height * (0.5 + 0.38 * cos(t * p[1] + p[3]))).toFloat())
        // A bell-shaped radial fade stands in for the blur: soft edges without a bright core and without a blur
        // pass (works for the exported image too).
        val r = (d * p[4] * 0.62).toFloat()
        val stops = blobFalloff.map { (at, a) -> at to color.copy(alpha = 0.62f * a) }.toTypedArray()
        drawCircle(Brush.radialGradient(*stops, center = center, radius = r), r, center)
    }
}

/** Gaussian-like falloff (position → relative alpha) for the blobs. */
private val blobFalloff = listOf(0f to 1f, 0.15f to 0.93f, 0.3f to 0.75f, 0.45f to 0.52f, 0.6f to 0.3f, 0.75f to 0.13f, 0.9f to 0.03f, 1f to 0f)

private val curveFreqs = DoubleArray(121) { 20.0 * 1000.0.pow(it / 120.0) }

/** The user's curve in the theme's colours, soft fill to the 0 dB line (iOS: PosterCurve). */
fun DrawScope.drawPresetCurve(bands: List<PEQBand>, theme: PresetTheme, zeroLine: Color) {
    val resp = AirohaPEQ.responseDB(bands, curveFreqs)
    val peak = max(6.0, resp.maxOf { abs(it) })
    fun pt(i: Int) = Offset(i.toFloat() / curveFreqs.lastIndex * size.width, (size.height / 2 - resp[i] / peak * (size.height / 2 - 3)).toFloat())
    val line = Path().apply { curveFreqs.indices.forEach { if (it == 0) moveTo(pt(it).x, pt(it).y) else lineTo(pt(it).x, pt(it).y) } }
    val fill = Path().apply { addPath(line); lineTo(size.width, size.height / 2); lineTo(0f, size.height / 2); close() }
    val brush = Brush.horizontalGradient(listOf(theme.colors[0], theme.colors[4], theme.colors[8]))
    drawLine(zeroLine, Offset(0f, size.height / 2), Offset(size.width, size.height / 2), 1.5f,
        pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(4f, 6f)))
    drawPath(fill, brush, alpha = 0.22f)
    drawPath(line, brush, style = Stroke(size.height * 0.055f, cap = StrokeCap.Round, join = StrokeJoin.Round))
}

/** The FlyEQ mark: the app icon (the glass blob, light) as a rounded square, the same as on iOS. */
private val appMark by lazy {
    android.graphics.BitmapFactory.decodeResource(io.github.janhurn9400.flyeq.FlyEQApp.instance.resources,
        io.github.janhurn9400.flyeq.R.drawable.app_mark).asImageBitmap()
}

fun DrawScope.drawAppMark(topLeft: Offset, s: Float) {
    val shape = Path().apply { addRoundRect(RoundRect(Rect(topLeft, Size(s, s)), CornerRadius(s * 0.2237f))) }
    clipPath(shape) {
        drawImage(appMark, dstOffset = IntOffset(topLeft.x.roundToInt(), topLeft.y.roundToInt()),
            dstSize = IntSize(s.roundToInt(), s.roundToInt()), filterQuality = FilterQuality.High)
    }
    // A hairline edge, so the pale icon keeps its outline on white cards and small sizes.
    val w = maxOf(1f, s / 90f)
    drawRoundRect(Color(0xFFD9D4ED), topLeft + Offset(w / 2, w / 2), Size(s - w, s - w), CornerRadius(s * 0.2237f - w / 2), style = Stroke(w))
}

@Composable
fun AppMark(modifier: Modifier) {
    Canvas(modifier.aspectRatio(1f)) { drawAppMark(Offset.Zero, size.minDimension) }
}

/** QR module grid (ZXing, no quiet zone). Correction H leaves room for the logo; long transfer codes use M. */
class QRMatrix private constructor(val size: Int, private val modules: BooleanArray) {
    operator fun get(x: Int, y: Int) = modules[y * size + x]
    fun isFinder(x: Int, y: Int) = (x < 7 && y < 7) || (x >= size - 7 && y < 7) || (x < 7 && y >= size - 7)

    companion object {
        fun of(text: String, high: Boolean = true): QRMatrix? = runCatching {
            val m = Encoder.encode(text, if (high) ErrorCorrectionLevel.H else ErrorCorrectionLevel.M,
                mapOf(EncodeHintType.CHARACTER_SET to "UTF-8")).matrix
            QRMatrix(m.width, BooleanArray(m.width * m.height) { m.get(it % m.width, it / m.width).toInt() == 1 })
        }.getOrNull()

        /** The cleared square in the middle: about 22 % of the width, odd so it stays centred. */
        fun logoModules(n: Int): Int {
            val k = (n * 0.22).roundToInt()
            return if (k % 2 == n % 2) k else k + 1
        }
    }
}

/** A styled QR code: rounded modules and position markers, the FlyEQ mark in the middle (iOS: QRCodeView). */
fun DrawScope.drawQR(m: QRMatrix, ink: Color, logo: Boolean = true) {
    val side = min(size.width, size.height)
    val cell = side / m.size
    val hole = if (logo) QRMatrix.logoModules(m.size) else 0
    val lo = (m.size - hole) / 2
    val hi = lo + hole
    for (y in 0 until m.size) for (x in 0 until m.size) {
        if (!m[x, y] || m.isFinder(x, y)) continue
        if (hole > 0 && x in lo until hi && y in lo until hi) continue
        val inset = cell * 0.06f
        val w = cell - 2 * inset
        drawRoundRect(ink, Offset(x * cell + inset, y * cell + inset), Size(w, w), CornerRadius(w * 0.38f))
    }
    for ((fx, fy) in listOf(0 to 0, m.size - 7 to 0, 0 to m.size - 7)) {
        val o = Rect(fx * cell, fy * cell, (fx + 7) * cell, (fy + 7) * cell)
        val ring = Path().apply {
            fillType = PathFillType.EvenOdd
            addRoundRect(RoundRect(o, CornerRadius(cell * 2.2f)))
            addRoundRect(RoundRect(o.deflate(cell), CornerRadius(cell * 1.5f)))
        }
        drawPath(ring, ink)
        drawRoundRect(ink, o.deflate(cell * 2).topLeft, o.deflate(cell * 2).size, CornerRadius(cell * 0.9f))
    }
    if (logo) {
        val s = side * (QRMatrix.logoModules(m.size) - 2) / m.size
        drawAppMark(Offset((side - s) / 2, (side - s) / 2), s)
    }
}

@Composable
fun QRCode(text: String, ink: Color, modifier: Modifier, logo: Boolean = true) {
    val m = remember(text, logo) { QRMatrix.of(text, high = logo) } ?: return
    Canvas(modifier.aspectRatio(1f)) { drawQR(m, ink, logo) }
}

/** Finds FlyEQ links in QR codes of a picture (a screenshot of a Reddit post, say). */
object QRReader {
    fun link(text: String?): String? = text?.trim()?.takeIf { it.lowercase().startsWith("${SharedPreset.SCHEME}://") }

    /** The first FlyEQ link, else an AirReps Studio sound link, anywhere in a pasted text (a Reddit post or a chat message around it is fine). */
    fun linkInText(text: String?): String? =
        text?.let { Regex("${SharedPreset.SCHEME}://[^\\s<>\"')\\]]+", RegexOption.IGNORE_CASE).find(it)?.value ?: EQTextImport.studioLink(it) }

    /** The FlyEQ link on the clipboard, if any (Android shows its own "pasted from" note). */
    fun pastedLink(context: android.content.Context): String? {
        val clip = context.getSystemService(android.content.ClipboardManager::class.java)?.primaryClip ?: return null
        return (0 until clip.itemCount).firstNotNullOfOrNull { linkInText(clip.getItemAt(it).coerceToText(context)?.toString()) }
    }

    /** The clipboard's text (EQ text import). */
    fun pastedText(context: android.content.Context): String? {
        val clip = context.getSystemService(android.content.ClipboardManager::class.java)?.primaryClip ?: return null
        return (0 until clip.itemCount).firstNotNullOfOrNull { clip.getItemAt(it).coerceToText(context)?.toString()?.takeIf(String::isNotBlank) }
    }

    fun links(bitmap: Bitmap): List<String> {
        // Big photos: also try a smaller copy, small QR codes in a big screenshot: the full size.
        val sizes = listOf(bitmap.width, 1600, 900).filter { it <= bitmap.width }.distinct()
        for (w in sizes) {
            val b = if (w == bitmap.width) bitmap else Bitmap.createScaledBitmap(bitmap, w, (bitmap.height * w.toDouble() / bitmap.width).roundToInt().coerceAtLeast(1), true)
            val px = IntArray(b.width * b.height).also { b.getPixels(it, 0, b.width, 0, 0, b.width, b.height) }
            decode(RGBLuminanceSource(b.width, b.height, px))?.let { return listOf(it) }
        }
        return emptyList()
    }

    fun decode(source: LuminanceSource): String? {
        val hints = mapOf(DecodeHintType.TRY_HARDER to true, DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE))
        for (s in listOf(source, source.invert())) {
            val text = runCatching { QRCodeReader().decode(BinaryBitmap(HybridBinarizer(s)), hints).text }.getOrNull()
            link(text)?.let { return it }
        }
        return null
    }
}
