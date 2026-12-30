package io.github.janhurn9400.flyeq.race

// Safety gate for everything FlyEQ sends (CLAUDE.md "Harte Regeln").
// Mirror of RaceKit/OutgoingGuard.swift and check_outgoing() in tools/race_cli.py. A write gets in here only after
// it was tested with the CLI and approved by the user, and it is listed in docs/protocol.md under
// "Approved write commands". Nothing reaches the socket without passing [check].

object OutgoingGuard {
    /** Writes: setting id → allowed values. */
    val approvedSettings: Map<Int, Set<Int>> = mapOf(
        SettingID.NOISE_CONTROL to setOf(1, 2, 3, 4), // approved + verified 2026-12-03
        SettingID.EQ_PRESET to setOf(0, 1, 2, 3, 4), // approved + verified 2026-12-03
        // Approved by the user 2026-12-04 without a prior CLI test (commands from Flycc capture / sonabud).
        // The session reads the settings back after every write.
        SettingID.WEAR_DETECTION to setOf(0, 1),
        SettingID.ANC_FILTER to setOf(1, 2, 3),
        SettingID.GAME_MODE to setOf(0, 1),
        SettingID.WIND_NOISE to setOf(0, 1),
        SettingID.HEAD_TRACKING to setOf(1, 2, 3),
        SettingID.CONVERSATION_AWARENESS to setOf(1, 2),
        // Flycc Android capture, approved + verified with the CLI 2026-12-05 (tools/test_new_settings.sh).
        BudsOption.PRESS_SENSITIVITY_LEFT.raw to BudsOption.PRESS_SENSITIVITY_RANGE.toSet(),
        BudsOption.PRESS_SENSITIVITY_RIGHT.raw to BudsOption.PRESS_SENSITIVITY_RANGE.toSet(),
        BudsOption.PRESS_TIMING.raw to BudsOption.PRESS_TIMING.values.toSet(),
        BudsOption.WIND_SENSITIVITY.raw to setOf(0, 1, 2),
        BudsOption.END_CALL.raw to setOf(0, 1),
        // Headset colour of the Max V3 TB, USB-C colours only: verified with the CLI 2026-12-28 (7 -> 6), in the iPhone
        // and Mac app since then, asked for on Android 2026-12-29. `BudsSession.setHeadsetColor` checks the headphones first.
        HeadsetColor.SETTING to setOf(5, 6, 7, 8, 9),
        // The four "More from the Earbuds" feature toggles. NOT yet verified with FlyEQ's own CLI: the values come
        // from AirReps Studio's Flycc reverse engineering (SettingFragment; its yfy library ships all four as
        // working toggles, the case chime was flipped and read back on real buds by its parity harvest
        // 2026-12-29, and none of the four is ACK-only in the 865.10 SET_SETTING jump table). Head gestures
        // toggle bit 0x10 and keep the low nibble (nod/shake), so 0x00/0x01/0x10/0x11 are the writable bytes.
        ExtraSetting.HEY_SIRI.index to setOf(0, 1),
        ExtraSetting.CONNECTION_POPUP.index to setOf(0, 1),
        ExtraSetting.CASE_CHIME.index to setOf(0, 1),
        ExtraSetting.HEAD_GESTURES.index to setOf(0x00, 0x01, 0x10, 0x11),
    )

    /** Whether every value of a further setting may be written (the UI enables its control only then). */
    fun isApproved(option: BudsOption): Boolean =
        approvedSettings[option.raw]?.containsAll(option.values) == true

    /** Read only: `0x2C83` modules from the Airoha SDK (touch, auto power off, in-ear, share mode). */
    private val mmiReadModules = setOf(0, 1, 2, 12)

    data class Verdict(val allowed: Boolean, val reason: String)

    fun check(frame: ByteArray): Verdict {
        val p = RaceFrame.decodeOrNull(frame) ?: return Verdict(false, "not a valid RACE frame: ${frame.hex()}")
        if (p.type != RaceType.COMMAND) return Verdict(false, "only CMD (0x5A) allowed")
        val d = p.payload

        if (p.id == RaceID.PEQ_REALTIME) {
            // approved + verified 2026-12-03 (audible, both buds, frequency/sign checked with test tones)
            checkRealtimePEQ(d)?.let { return Verdict(false, "custom EQ invalid: $it") }
            return Verdict(true, "Custom EQ live (approved)")
        }
        // Transparency level: approved + verified with the CLI 2026-12-16 (TransparencyGain.kt). The read
        // (0x0901 module 7) is checked before the slot rules, which allow 0x0901 only with module 0.
        if (p.id == TransparencyGain.ANC_ID) {
            TransparencyGain.check(d)?.let { return Verdict(false, "transparency level: $it") }
            return Verdict(true, "Transparency level (approved)")
        }
        if (p.id == RaceID.EQ_CURRENT && TransparencyGain.isReadPayload(d)) return Verdict(true, "Read transparency level")
        if (p.id in setOf(RaceID.NVKEY_WRITE, RaceID.NVKEY_PREPARE, RaceID.RELAY, RaceID.PEQ_GROUP_APPLY,
                RaceID.EQ_SELECT, RaceID.EQ_CURRENT)
        ) {
            // custom EQ slots: approved + verified with the CLI 2026-12-05 (overwrite slot 1, create free slot 3)
            PEQSlots.check(p.id, d)?.let { return Verdict(false, "EQ slot: $it") }
            return Verdict(true, "EQ slot (approved)")
        }
        if (p.id == RaceID.TARGETS && d.isEmpty()) return Verdict(true, "Read targets")
        if (p.id == RaceID.NVKEY_READ && d.size == 4) return Verdict(true, "Read NVKEY")
        if (p.id == RaceID.MMI_CONFIG_GET && d.size == 2 && d.u16(0) in mmiReadModules) {
            return Verdict(true, "Read MMI config")
        }
        // Read only, verified with the CLI on AB1571AM 2026-12-08 (protocol.md, "Read-only SDK commands").
        if (p.id == RaceID.AUDIO_LINK && d.isEmpty()) return Verdict(true, "Read audio link")
        if (p.id == RaceID.BUILD_INFO && d.isEmpty()) return Verdict(true, "Read build info")
        if (p.id == RaceID.VENDOR && d.isNotEmpty()) {
            val sub = d.u8(0)
            if (sub == VendorSub.SETTINGS && d.size == 1) return Verdict(true, "Read settings")
            if (sub == VendorSub.INFO && d.size == 7) return Verdict(true, "Read device info")
            if (sub == VendorSub.SET && d.size == 5 && d.u8(2) == 0 && d.u8(3) == 0 &&
                approvedSettings[d.u8(1)]?.contains(d.u8(4)) == true
            ) {
                return Verdict(true, "Setting 0x%02X set (approved)".format(d.u8(1)))
            }
        }
        return Verdict(false, "not approved: ${frame.hex()}")
    }

    /** Structure check for `0x0E03` payloads, mirror of check_peq_realtime() in tools/race_cli.py. Null = allowed. */
    internal fun checkRealtimePEQ(payload: ByteArray): String? {
        val blocks = AirohaPEQ.parseRealtimePayload(payload) ?: return "layout"
        val allowedRates = AirohaPEQ.realtimeRates.mapNotNull { AirohaPEQ.rateIDs[it] }.toSet()
        if (blocks.size !in 1..allowedRates.size) return "${blocks.size} blocks"
        val rates = blocks.map { it.rateID }
        if (rates.toSet().size != rates.size || !allowedRates.containsAll(rates)) return "rates $rates"
        for (b in blocks) {
            val n = if (b.shorts.isEmpty()) 0 else b.shorts[0].toInt()
            if (n !in 1..AirohaPEQ.MAX_BANDS || b.shorts.size != 3 + 10 * n) return "band count $n"
        }
        return null
    }
}
