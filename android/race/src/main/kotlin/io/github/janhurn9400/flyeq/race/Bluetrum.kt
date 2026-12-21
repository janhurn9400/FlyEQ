package io.github.janhurn9400.flyeq.race

/**
 * Bluetrum earbuds (BT892x/BT893x), e.g. the "Pro 3 SE" / XiaoBai (issue #11): read-only support over classic SPP.
 * Mirror of RaceKit's `Bluetrum`. Ported from **AirReps Studio** (MIT, `src/lib/bluetrum.ts`,
 * `docs/bluetrum-pro3-se.md`, hardware-verified there on a real Pro 3 SE). The four reads are now also confirmed on
 * our side (2026-12-21) against a real Bluetrum pair that surfaced in the issue #13 report under the generic classic
 * name "AirPods Pro" (most likely the Pro 3 SE of #14/#11); the BES2600 ("CsPro2") in that report answered nothing.
 * Transport: classic SPP/RFCOMM channel 1 (`0x1101`). Only the four ASCII read queries are ever sent; the writes
 * and the FOT/OTA auth magic are deliberately absent (CLAUDE.md hard rules).
 */
object Bluetrum {
    const val SPP_UUID = "00001101-0000-1000-8000-00805f9b34fb"
    const val FIND_MY_SERVICE = "4715650b-5e9d-4ac2-b898-a4fc0aa5df78"
    const val TIMEOUT_MS = 2_000L

    /** The FOT/OTA unlock magic. **Never sent** — it latches the firmware into OTA mode and swallows later SPP frames. */
    val FOT_AUTH_MAGIC = byteArrayOf(0xCC.toByte(), 0xAA.toByte(), 0x55, 0xEE.toByte(), 0x12, 0x19, 0xE4.toByte())

    /** The four ASCII read queries. `EQ?#` is the handshake and must answer with a valid CRC. */
    val probeReads: List<Pair<ByteArray, String>> = listOf(
        "EQ?#".toByteArray(Charsets.US_ASCII) to "EQ",
        "ANC?".toByteArray(Charsets.US_ASCII) to "Noise control",
        "DR?#".toByteArray(Charsets.US_ASCII) to "Dynamic range (DRC)",
        "aec?".toByteArray(Charsets.US_ASCII) to "Call mic / AEC",
    )

    /** Read-only allowlist: exactly the four ASCII query frames, nothing else. */
    object Guard {
        fun check(frame: ByteArray): Boolean = probeReads.any { it.first.contentEquals(frame) }
    }

    /** CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, non-reflected), little-endian on the wire. */
    fun crc16(bytes: ByteArray, end: Int = bytes.size, seed: Int = 0xFFFF): Int {
        var crc = seed and 0xFFFF
        for (i in 0 until end) {
            crc = crc xor ((bytes[i].toInt() and 0xFF) shl 8)
            repeat(8) {
                crc = if (crc and 0x8000 != 0) ((crc shl 1) xor 0x1021) and 0xFFFF else (crc shl 1) and 0xFFFF
            }
        }
        return crc
    }

    fun verifyCrc16(frame: ByteArray): Boolean {
        if (frame.size < 3) return false
        val expected = crc16(frame, frame.size - 2)
        val got = (frame[frame.size - 2].toInt() and 0xFF) or ((frame[frame.size - 1].toInt() and 0xFF) shl 8)
        return expected == got
    }

    data class EqCaps(val protocolVersion: Int, val maxBands: Int, val ancEqSupported: Boolean)
    data class DrcCaps(val protocolVersion: Int, val bands: Int)
    data class Aec(
        val micAnalogGain: Int, val micDigitalGain: Int, val micPostGain: Int,
        val noiseThreshold: Int, val echoLevel: Int, val farOffset: Int,
    )

    private fun ByteArray.u(i: Int) = this[i].toInt() and 0xFF

    /**
     * Scan the reply for the first `len`-byte window that `parse` accepts. Some Bluetrum units flood the SPP debug
     * endpoint with CSV log telemetry (seen in the #13 report), so the real frame can sit at an arbitrary offset, not
     * at the start. CRC/signature checks inside `parse` reject the noise; Studio's RX matcher only looks at offset 0.
     */
    private fun <T> scanFrame(f: ByteArray, len: Int, parse: (ByteArray) -> T?): T? {
        if (f.size < len) return null
        for (i in 0..(f.size - len)) {
            parse(f.copyOfRange(i, i + len))?.let { return it }
        }
        return null
    }

    fun parseEqCaps(f: ByteArray): EqCaps? = scanFrame(f, 12) { frame ->
        if (frame.u(0) != 0x45 || frame.u(1) != 0x51 || (frame.u(2) != 0x30 && frame.u(2) != 0x31) || frame.u(3) != 0x2A) return@scanFrame null
        if (!verifyCrc16(frame) || (frame.u(4) or (frame.u(5) shl 8)) != 6) return@scanFrame null
        EqCaps(if (frame.u(2) == 0x31) 1 else 0, if (frame.u(6) == 0) 10 else frame.u(6), frame.u(9) and 0x01 != 0)
    }

    fun parseDrcCaps(f: ByteArray): DrcCaps? = scanFrame(f, 12) { frame ->
        if (frame.u(0) != 0x44 || frame.u(1) != 0x52 || frame.u(3) != 0x2A || !verifyCrc16(frame)) return@scanFrame null
        DrcCaps(maxOf(0, frame.u(2) - 0x30), frame.u(6))
    }

    /** `ANC?` answers `"ANC*"` when the noise-control subsystem is present (no mode read-back opcode). */
    fun ancPresent(f: ByteArray): Boolean =
        scanFrame(f, 4) { w -> if (w.u(0) == 0x41 && w.u(1) == 0x4E && w.u(2) == 0x43 && w.u(3) == 0x2A) true else null } ?: false

    /**
     * Parse an 11-byte `aec?` reply. No CRC in this frame, so reject a window whose 4th byte is `'?'` — that is our
     * own `aec?` query echoed back, never a real reply (hardware shows a gain byte there, e.g. `08`).
     */
    fun parseAec(f: ByteArray): Aec? = scanFrame(f, 11) { w ->
        if (w.u(0) != 0x61 || w.u(1) != 0x65 || w.u(2) != 0x63 || w.u(3) == 0x3F) return@scanFrame null
        Aec(w.u(3), w.u(4), w.u(5) and 0x0F, w.u(6) or (w.u(7) shl 8), w.u(8), w.u(9))
    }

    /** A readable one-line summary of a reply, or null to fall back to the raw hex. */
    fun describe(label: String, bytes: ByteArray): String? = when {
        label == "EQ" -> parseEqCaps(bytes)?.let { "${it.maxBands} bands" + if (it.ancEqSupported) " · ANC EQ" else "" }
        label == "Noise control" -> if (ancPresent(bytes)) "supported" else null
        label == "Dynamic range (DRC)" -> parseDrcCaps(bytes)?.let { "${it.bands} bands" }
        label == "Call mic / AEC" -> parseAec(bytes)?.let { "mic gain ${it.micAnalogGain}/${it.micDigitalGain}/${it.micPostGain}" }
        else -> null
    }

    /** SPP present and no Airoha channel: the read test may be offered (same check as Huilian). */
    fun canProbe(uuids: List<String>?): Boolean {
        val set = uuids?.map(UnknownDevice::normalizedUUID)?.toSet() ?: return false
        return UnknownDevice.normalizedUUID(SPP_UUID) in set && set.none { it in UnknownDevice.raceUUIDs }
    }
}
