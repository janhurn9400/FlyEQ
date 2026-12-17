package io.github.janhurn9400.flyeq.race

/**
 * Huilian earbuds (StarFun app, no RACE): recognition from the system's SDP cache and a harmless read test.
 * Facts from OpenHuilian (github.com/spacedouut/OpenHuilian, checked there on an H3Pro Max3), never tested by us on
 * real hardware. Confirmed by the StarFun APK (SDK `com.sjbt`: SPP via UUID 0x1101, 3 s per command). Details and the
 * commands that must never be sent: docs/protocol.md → "Huilian earbuds".
 *
 * Frames: request `C0 <cmd>`, reply `C0 <cmd> <len> <payload>`. Only reads, only the four in [probeReads]. StarFun
 * sends a handshake (`C0 01`) first; we do not, so "no answer" is a possible result.
 */
object Huilian {
    /** Serial Port Profile: Huilian buds publish their command channel (`SL_SPP`, RFCOMM 3) under it. */
    const val SPP_UUID = "00001101-0000-1000-8000-00805f9b34fb"
    /** Apple Accessory Protocol server, which the Huilian firmware publishes for its AirPods emulation. */
    const val AAP_UUID = "74ec2172-0bad-4d01-8f77-997b2be0722a"

    /** The harmless read test: model, firmware, battery, ANC mode. Nothing else is ever sent. */
    /** Per command, as StarFun waits. */
    const val TIMEOUT_MS = 3_000L

    val probeReads: List<Pair<Int, String>> = listOf(
        0x03 to "Model",
        0x05 to "Firmware",
        0x09 to "Battery",
        0x59 to "ANC mode",
    )

    /** Audio device with SPP but without the Airoha channel: the read test may be offered. */
    fun canProbe(uuids: List<String>?): Boolean {
        val set = uuids?.map(UnknownDevice::normalizedUUID)?.toSet() ?: return false
        return SPP_UUID in set && set.none { it in UnknownDevice.raceUUIDs }
    }

    /** SPP plus the AirPods emulation and no Airoha channel: very likely Huilian. */
    fun looksLikeHuilian(uuids: List<String>?): Boolean =
        canProbe(uuids) && uuids!!.any { UnknownDevice.normalizedUUID(it) == AAP_UUID }

    fun readFrame(cmd: Int): ByteArray = byteArrayOf(0xC0.toByte(), cmd.toByte())

    /** Read-only allowlist for the Huilian channel: exactly `C0 <one of probeReads>`, no payload. */
    object Guard {
        private val allowed = probeReads.map { it.first }.toSet()
        fun check(frame: ByteArray): Boolean =
            frame.size == 2 && frame[0] == 0xC0.toByte() && (frame[1].toInt() and 0xFF) in allowed
    }

    /** Collects `C0 <cmd> <len> <payload>` replies from a byte stream. */
    class ReplyReader {
        private val buffer = ArrayList<Byte>()

        /** Adds bytes; returns the payload of the reply to [cmd] once complete, else null. */
        fun feed(bytes: ByteArray, cmd: Int): ByteArray? {
            bytes.forEach { buffer.add(it) }
            while (true) {
                val start = buffer.indexOf(0xC0.toByte())
                if (start < 0) { buffer.clear(); return null }
                if (start > 0) repeat(start) { buffer.removeAt(0) }
                if (buffer.size < 3) return null
                val len = buffer[2].toInt() and 0xFF
                if (buffer.size < 3 + len) return null
                val frameCmd = buffer[1].toInt() and 0xFF
                val payload = ByteArray(len) { buffer[3 + it] }
                repeat(3 + len) { buffer.removeAt(0) }
                if (frameCmd == cmd) return payload
            }
        }
    }

    /** Readable form of an answer for the report and the dialog; null when the bytes do not fit. */
    fun describe(cmd: Int, payload: ByteArray): String? = when (cmd) {
        0x03, 0x05 -> payload.takeIf { p -> p.isNotEmpty() && p.all { it in 0x20..0x7E } }?.toString(Charsets.US_ASCII)
        0x09 -> battery(payload)?.describe()
        0x59 -> noiseMode(payload)?.label
        else -> null
    }

    /** One battery byte: 0xFF not there, 0x7F unknown, bit 7 charging, else 0…100 %. */
    fun level(raw: Int): CloneBatteryLevel = when (raw) {
        0xFF, 0x7F -> CloneBatteryLevel(null, false)
        in 0x80 until 0xFF -> CloneBatteryLevel(minOf(100, raw - 0x80), true)
        in 0..100 -> CloneBatteryLevel(raw, false)
        else -> CloneBatteryLevel(null, false)
    }

    /** `C0 09`: right, left, case (StarFun `HomeActivity2.setBatteryInfo`, via AirReps Studio). */
    fun battery(payload: ByteArray): CloneBattery? = payload.takeIf { it.size >= 3 }?.let { p ->
        CloneBattery(left = level(p[1].toInt() and 0xFF), right = level(p[0].toInt() and 0xFF), case = level(p[2].toInt() and 0xFF))
    }

    /** `C0 59`: OpenHuilian's index into {0, 1, 2, 5}; Studio reads 3 as adaptive too. */
    fun noiseMode(payload: ByteArray): CloneNoiseMode? = when (payload.firstOrNull()?.toInt()?.and(0xFF)) {
        0 -> CloneNoiseMode.OFF
        1 -> CloneNoiseMode.ANC
        2 -> CloneNoiseMode.TRANSPARENCY
        3, 5 -> CloneNoiseMode.ADAPTIVE
        else -> null
    }
}

/** Battery of one side or the case as Huilian and HR builds report it: null percent = not there or unknown. */
data class CloneBatteryLevel(val percent: Int?, val charging: Boolean) {
    fun describe() = percent?.let { if (charging) "$it % (charging)" else "$it %" } ?: "–"
}

data class CloneBattery(val left: CloneBatteryLevel, val right: CloneBatteryLevel, val case: CloneBatteryLevel) {
    fun describe() = "L ${left.describe()}, R ${right.describe()}, Case ${case.describe()}"
}

enum class CloneNoiseMode(val id: String, val label: String) {
    OFF("off", "Off"), ANC("anc", "ANC"), TRANSPARENCY("transparency", "Transparency"), ADAPTIVE("adaptive", "Adaptive")
}
