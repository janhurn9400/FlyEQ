package io.github.janhurn9400.flyeq.race

/**
 * HR builds (Airoha 1562AE/E with the BullSuper / G&Link app): settings run over plain-text AT commands on classic
 * SPP 0x1101, not over Flycc's RACE channel. From the BullSuper APK (v1.4.58), never tested by us on real hardware;
 * details and the commands that must never be sent: docs/protocol.md → "HR builds".
 *
 * Only one command is ever sent: `AT+CB` (the status read BullSuper sends on every connect). Answer: lines `KEY=value`.
 */
object HR {
    /** Classic Serial Port Profile, where BullSuper talks AT. */
    const val SPP_UUID = "00001101-0000-1000-8000-00805f9b34fb"

    /** The read test: status of the buds. Nothing else is ever sent. */
    val READ_STATUS: ByteArray = "AT+CB\r\n".toByteArray(Charsets.US_ASCII)

    /** Per read, as long as BullSuper waits before giving up. */
    const val TIMEOUT_MS = 3_000L

    /** Read-only allowlist for the AT channel: exactly `AT+CB\r\n`. */
    object Guard {
        fun check(frame: ByteArray): Boolean = frame.contentEquals(READ_STATUS)
    }

    /** Chip families HR builds run on (AirReps community table: Airoha 1562AE/E, a few 1563). */
    val CHIP_FAMILIES = listOf("AB1562", "AB1563")

    /**
     * Read without sending anything: the chip name (NVKEY 0x1002, read on every connect) is one of [CHIP_FAMILIES] and
     * the buds offer classic SPP. Only then the check is offered; TigerBuilder builds on the same chip also match, so
     * only the `AT+CB` answer decides.
     */
    fun mightBeHR(chipName: String?, uuids: List<String>?): Boolean =
        chipName != null && CHIP_FAMILIES.any { chipName.uppercase().startsWith(it) } && canProbe(uuids)

    /** Connected Airoha buds with a classic SPP channel too: the HR check may be offered. */
    fun canProbe(uuids: List<String>?): Boolean {
        val set = uuids?.map(UnknownDevice::normalizedUUID)?.toSet() ?: return true // cache unknown: let the user try
        return SPP_UUID in set
    }

    /**
     * `KEY=value` pairs from the answer text. Serial numbers (`SN…`) are dropped: they never go into a report.
     * Lines without `=` (e.g. `OK`) are ignored.
     */
    fun parse(text: String): Map<String, String> = text.split('\r', '\n')
        .mapNotNull { line ->
            val i = line.indexOf('=')
            if (i <= 0) return@mapNotNull null
            val key = line.substring(0, i).trim().removePrefix("+").uppercase()
            if (key.isEmpty() || key.startsWith("SN") || key.length > 12) null
            else key to line.substring(i + 1).trim().take(64)
        }
        .toMap()

    /** BullSuper only treats buds as its own when the status answer carries `CB=`. */
    fun isHR(answer: Map<String, String>): Boolean = answer.containsKey("CB")

    /** Battery `CC=` as "L 80 %, R 75 %, Case 40 %" when it has three numbers, else null. */
    fun battery(answer: Map<String, String>): String? {
        val raw = answer["CC"] ?: return null
        if (raw.split(',').mapNotNull { it.trim().toIntOrNull() }.size < 3) return null
        return parseBattery(raw).describe()
    }

    /** `CC=<L>,<R>,<Case>`; ≥ 128 = charging, 127 and 255 = not there (BullSuper, via AirReps Studio). */
    fun parseBattery(raw: String): CloneBattery {
        val parts = raw.split(',').map { it.trim().toIntOrNull() }
        fun level(i: Int): CloneBatteryLevel {
            val n = parts.getOrNull(i)
            if (n == null || n < 0 || n == 127 || n == 255) return CloneBatteryLevel(null, false)
            val charging = n >= 128
            val pct = if (charging) n - 128 else n
            return if (pct <= 100) CloneBatteryLevel(pct, charging) else CloneBatteryLevel(null, false)
        }
        return CloneBattery(level(0), level(1), level(2))
    }

    /** `CE=`: 0 ANC, 1 off, 2 transparency, 3 adaptive (BullSuper `DevFragment`, via AirReps Studio). */
    fun noiseMode(code: Int): CloneNoiseMode? = when (code) {
        0 -> CloneNoiseMode.ANC
        1 -> CloneNoiseMode.OFF
        2 -> CloneNoiseMode.TRANSPARENCY
        3 -> CloneNoiseMode.ADAPTIVE
        else -> null
    }

    /** `CH=` is 1-based (1…7); 0-based here, 6 = custom EQ. */
    fun eqPreset(raw: String): Int = raw.trim().toIntOrNull()?.let { (it - 1).coerceIn(0, 6) } ?: 0

    /** `CB=<version>,<…>`: the version part, e.g. `05E_1562AE`. */
    fun version(answer: Map<String, String>): String? = answer["CB"]?.split(',')?.first()?.trim()

    /** Version 02/04/14 builds have no noise control selection (BullSuper, via AirReps Studio). */
    fun hasNoiseSelection(answer: Map<String, String>): Boolean? =
        version(answer)?.let { v -> listOf("02", "04", "14").none { v.contains(it) } }
}
