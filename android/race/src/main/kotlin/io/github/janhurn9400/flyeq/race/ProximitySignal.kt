package io.github.janhurn9400.flyeq.race

/**
 * The pop-up signal earbuds broadcast over Bluetooth LE: Apple's proximity pairing advertisement (company `0x004C`,
 * type `0x07`), which the clones imitate. Received only, nothing is ever sent. Field layout from CAPod (GPL-3.0,
 * github.com/d4rken-org/capod); the short form and the open battery bytes were seen on real clones
 * (docs/protocol.md → "Pop-up signal"). Test vectors: `shared/fixtures/proximity-signals.json`.
 */
class ProximitySignal private constructor(private val raw: ByteArray) {
    enum class Form {
        /** Type, `0x19` or (some clones) `0x13`, `01`, model, status, battery … */
        STATUS,
        /** `07 0F 00`: names the sender's own Bluetooth address, the one it is paired with. */
        SHORT,
        /** Anything else of type `0x07`, for example the scrambled signals of genuine devices. Not decoded. */
        OTHER,
    }

    enum class Lid { OPEN, CLOSED }

    /** Percent, or null when the signal says "not there". */
    data class Level(val percent: Int?, val charging: Boolean)

    /** One reading. Over-ear headphones have a single battery, earbuds up to three. */
    data class Batteries(val headphones: Level? = null, val left: Level? = null, val right: Level? = null, val case: Level? = null)

    val form: Form = when {
        raw.u8(1) == 0x0F && raw.size >= 17 && raw.u8(2) == 0 -> Form.SHORT
        (raw.u8(1) == 0x19 || raw.u8(1) == 0x13) && raw.u8(2) == 1 -> Form.STATUS
        else -> Form.OTHER
    }

    /** As broadcast, high byte first. The short form of a Max V3 TB sometimes names another model than it is. */
    val model: Int? = if (form == Form.OTHER) null else (raw.u8(3) shl 8) or raw.u8(4)
    val modelName: String? get() = MODELS[model]
    val isHeadphones: Boolean get() = model in HEADPHONES

    /** Short form only: the paired address ("AA:BB:…"). Personal: show it masked, never log or share it. */
    val address: String? = if (form != Form.SHORT) null else (5..10).joinToString(":") { "%02X".format(raw.u8(it)) }

    private val status get() = raw.u8(5)
    // Values belong to left/right when the left one is the main earbud, otherwise the other way round.
    private val flipped get() = status and 0x20 == 0

    /** The documented reading in 10 % steps. Some clones never update it (Max V3 TB: always 90 %). */
    val standard: Batteries? = if (form != Form.STATUS) null else {
        val pods = raw.u8(6)
        val flags = raw.u8(7) shr 4
        fun step(n: Int) = if (n == 15) null else (n * 10).coerceAtMost(100)
        val first = Level(step(pods and 15), flags and 1 != 0)
        val second = Level(step(pods shr 4), flags and 2 != 0)
        if (isHeadphones) Batteries(headphones = first)
        else pair(first, second, Level(step(raw.u8(7) and 15), flags and 4 != 0))
    }

    /**
     * The reading in 1 % steps. Genuine devices encrypt these bytes; clones send them open. Null when they are
     * scrambled, missing or hold the default the Max V3 TB sends in its first short signals.
     */
    val open: Batteries? = when (form) {
        Form.STATUS -> if (!isOpen()) null else {
            val first = level(raw.u8(12))
            if (isHeadphones) Batteries(headphones = first) else pair(first, level(raw.u8(13)), level(raw.u8(14)))
        }
        // Checked on the Max V3 TB only, where it equals the status form sent seconds before.
        Form.SHORT -> if (!isHeadphones || raw.u8(11) == PLACEHOLDER) null else Batteries(headphones = level(raw.u8(12)))
        Form.OTHER -> null
    }

    /** Only while the case can know it: sent from inside the case, or with both earbuds in it. */
    val lid: Lid? = when {
        form != Form.STATUS || isHeadphones || status and 0x44 == 0 -> null
        raw.u8(8) and 0x08 == 0 -> Lid.OPEN
        else -> Lid.CLOSED
    }

    /** The bytes for display and reports, the address left out. */
    fun maskedHex(): String = raw.indices.joinToString(" ") { if (form == Form.SHORT && it in 5..10) "··" else "%02X".format(raw.u8(it)) }

    private fun pair(first: Level, second: Level, case: Level) =
        if (flipped) Batteries(left = second, right = first, case = case) else Batteries(left = first, right = second, case = case)

    private fun level(b: Int) = (b and 0x7F).let { if (it <= 100) Level(it, b and 0x80 != 0) else Level(null, false) }

    /** Encrypted bytes look random: a long run of zeros or an impossible percentage tells them apart. */
    private fun isOpen(): Boolean {
        if ((12..14).any { raw.u8(it).let { b -> b and 0x7F > 100 && b != 0xFF && b != 0x7F } }) return false
        if (raw.u8(1) == 0x13) return true // Genuine devices never send this length.
        var run = 0
        return (15 until raw.size).any { run = if (raw.u8(it) == 0) run + 1 else 0; run >= 6 }
    }

    companion object {
        const val COMPANY = 0x004C
        const val TYPE = 0x07
        private const val PLACEHOLDER = 0x35
        private val HEADPHONES = setOf(0x0A20, 0x1F20, 0x2D20)
        private val MODELS = mapOf(
            0x0220 to "1st generation", 0x0F20 to "2nd generation", 0x1320 to "3rd generation",
            0x1920 to "4th generation", 0x1B20 to "4th generation, ANC", 0x0E20 to "Pro", 0x1420 to "Pro 2",
            0x2420 to "Pro 2, USB-C", 0x2720 to "Pro 3", 0x0A20 to "Max", 0x1F20 to "Max, USB-C", 0x2D20 to "Max 2",
        )

        /** [data]: the manufacturer data of [COMPANY] without the company id. It can hold several messages in a row. */
        fun parse(data: ByteArray?): ProximitySignal? {
            var i = 0
            while (data != null && i + 2 <= data.size) {
                val end = i + 2 + data.u8(i + 1)
                if (end > data.size) return null
                if (data.u8(i) == TYPE && end - i >= 5) return ProximitySignal(data.copyOfRange(i, end))
                i = end
            }
            return null
        }

        /** Enough of an address to tell two apart, not enough to identify one. */
        fun maskAddress(address: String): String = "··:··:··:··:" + address.takeLast(5)
    }
}
