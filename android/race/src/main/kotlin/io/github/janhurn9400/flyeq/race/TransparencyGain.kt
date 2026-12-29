package io.github.janhurn9400.flyeq.race

// Transparency (passthrough) level: Airoha's ANC runtime gain, `0x0E06` sub `0F`, read back with `0x0901` module 7.
// Traced in the AB1571AM firmware and verified with the CLI on 2026-12-16 (docs/protocol.md, "Approved write
// commands"). The command only changes RAM; the buds store the value in NVKEY 0xE1E0 when they power off, so the level
// survives a restart by design. The Max V3 TB (AB1562E) takes the same command, verified on 2026-12-29 at -600, -300,
// +300 and +600, but forgets the level in the case, so the app keeps it and sets it again. Mirror of RaceKit/TransparencyGain.swift; fixtures: shared/fixtures/transparency-gain.json.

object TransparencyGain {
    /** `0x0E06` RACE_ANC; only sub `0F` (runtime gain) is ever sent. */
    const val ANC_ID = 0x0E06
    private const val SUB = 0x0F
    /** Payload byte 4: without 1 or 2 the firmware only answers. 2 was the value tested on the buds. */
    private const val TARGET = 2

    /** Allowed levels in 0.01 dB: −6 … +6 dB in 1 dB steps (the CLI tested −12 … +12 dB; above +6 nothing changes). */
    val range = -600..600
    const val STEP = 100
    /** Where the slider snaps: standard, clearer, clearest. */
    val detents = listOf(0, 300, 600)

    /**
     * Earbuds whose firmware was traced for this command. Other builds may differ, so they get no slider.
     * [info]: the `0x2100/09` answer.
     */
    fun isSupported(chip: ChipInfo?, info: ByteArray?): Boolean =
        chip?.name?.uppercase()?.startsWith("AB1571") == true || forgetsLevel(chip, info)

    /**
     * The Max V3 TB (project 0x81 on an AB1562). It does not keep the level itself, and the command changes the level
     * of whichever mode runs, noise cancelling included.
     */
    fun forgetsLevel(chip: ChipInfo?, info: ByteArray?): Boolean =
        chip != null && info != null && info.size > 1 && chip.name.uppercase().startsWith("AB1562") && info.u8(1) == 0x81

    /**
     * The level to set again on earbuds that forgot it, else null. [kept]: the user's choice, [reads]: what the
     * earbuds report. An unread level is no reason to send anything.
     */
    fun toRestore(kept: Int?, reads: Int?, mode: NoiseControl?): Int? =
        kept?.takeIf { reads != null && isAllowed(it) && it != reads && mode == NoiseControl.TRANSPARENCY }

    fun isAllowed(centi: Int): Boolean = centi in range && centi % STEP == 0

    /** `05 5A 07 00 06 0E 00 0F <gain s16 LE> 02`. */
    fun setFrame(centi: Int): ByteArray {
        val g = centi.coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()) and 0xFFFF
        return RaceFrame.encode(RaceType.COMMAND, ANC_ID, bytesOf(0, SUB, g and 0xFF, g shr 8, TARGET))
    }

    /** `05 5A 04 00 01 09 07 00`. */
    fun readFrame(): ByteArray = RaceFrame.encode(RaceType.COMMAND, RaceID.EQ_CURRENT, bytesOf(7, 0))

    fun isReadPayload(d: ByteArray): Boolean = d.size == 2 && d.u8(0) == 7 && d.u8(1) == 0

    /** Answer to [readFrame]: `07 00 <status> <gain s16 LE>`, status 0 = OK. */
    fun parseRead(d: ByteArray): Int? {
        if (d.size < 5 || d.u8(0) != 7 || d.u8(1) != 0 || d.u8(2) != 0) return null
        return d.u16(3).toShort().toInt()
    }

    /** Answer to [setFrame]: `<status> 0F <gain s16 LE> <target> …`, status 0 = OK. Returns the echoed gain. */
    fun parseSetAnswer(d: ByteArray): Int? {
        if (d.size < 4 || d.u8(0) != 0 || d.u8(1) != SUB) return null
        return d.u16(2).toShort().toInt()
    }

    /** Guard check for `0x0E06` payloads. Null = allowed. */
    fun check(d: ByteArray): String? {
        if (d.size != 5 || d.u8(0) != 0 || d.u8(1) != SUB || d.u8(4) != TARGET) return "only the runtime gain with target 2"
        val g = d.u16(2).toShort().toInt()
        return if (isAllowed(g)) null else "gain $g outside $range in steps of $STEP"
    }

    /** Short label for a level, e.g. "+3 dB", "0 dB". */
    fun label(centi: Int): String { val db = centi / 100; return if (db > 0) "+$db dB" else "$db dB" }
}
