package io.github.janhurn9400.flyeq.race

// Safety gate for everything FlyEQ sends (CLAUDE.md "Harte Regeln").
// Mirror of RaceKit/OutgoingGuard.swift and check_outgoing() in tools/race_cli.py. A write gets in here only after
// it was tested with the CLI and approved by the user, and it is listed in docs/protocol.md under
// "Freigegebene Schreib-Befehle". Nothing reaches the socket without passing [check].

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
    )

    /** Whether every value of a further setting may be written (the UI enables its control only then). */
    fun isApproved(option: BudsOption): Boolean =
        approvedSettings[option.raw]?.containsAll(option.values) == true

    /** Read only: `0x2C83` modules from the Airoha SDK (touch, auto power off, in-ear, share mode). */
    private val mmiReadModules = setOf(0, 1, 2, 12)

    data class Verdict(val allowed: Boolean, val reason: String)

    fun check(frame: ByteArray): Verdict {
        val p = RaceFrame.decodeOrNull(frame) ?: return Verdict(false, "kein gültiger RACE-Frame: ${frame.hex()}")
        if (p.type != RaceType.COMMAND) return Verdict(false, "nur CMD (0x5A) erlaubt")
        val d = p.payload

        if (p.id == RaceID.PEQ_REALTIME) {
            // approved + verified 2026-12-03 (audible, both buds, frequency/sign checked with test tones)
            checkRealtimePEQ(d)?.let { return Verdict(false, "Custom EQ ungültig: $it") }
            return Verdict(true, "Custom EQ live (freigegeben)")
        }
        if (p.id in setOf(RaceID.NVKEY_WRITE, RaceID.NVKEY_PREPARE, RaceID.RELAY, RaceID.PEQ_GROUP_APPLY,
                RaceID.EQ_SELECT, RaceID.EQ_CURRENT)
        ) {
            // custom EQ slots: approved + verified with the CLI 2026-12-05 (overwrite slot 1, create free slot 3)
            PEQSlots.check(p.id, d)?.let { return Verdict(false, "EQ-Platz: $it") }
            return Verdict(true, "EQ-Platz (freigegeben)")
        }
        if (p.id == RaceID.TARGETS && d.isEmpty()) return Verdict(true, "Ziele lesen")
        if (p.id == RaceID.NVKEY_READ && d.size == 4) return Verdict(true, "NVKEY lesen")
        if (p.id == RaceID.MMI_CONFIG_GET && d.size == 2 && d.u16(0) in mmiReadModules) {
            return Verdict(true, "MMI-Konfiguration lesen")
        }
        if (p.id == RaceID.VENDOR && d.isNotEmpty()) {
            val sub = d.u8(0)
            if (sub == VendorSub.SETTINGS && d.size == 1) return Verdict(true, "Einstellungen lesen")
            if (sub == VendorSub.INFO && d.size == 7) return Verdict(true, "Geräteinfo lesen")
            if (sub == VendorSub.SET && d.size == 5 && d.u8(2) == 0 && d.u8(3) == 0 &&
                approvedSettings[d.u8(1)]?.contains(d.u8(4)) == true
            ) {
                return Verdict(true, "Setting 0x%02X setzen (freigegeben)".format(d.u8(1)))
            }
        }
        return Verdict(false, "nicht freigegeben: ${frame.hex()}")
    }

    /** Structure check for `0x0E03` payloads, mirror of check_peq_realtime() in tools/race_cli.py. Null = allowed. */
    internal fun checkRealtimePEQ(payload: ByteArray): String? {
        val blocks = AirohaPEQ.parseRealtimePayload(payload) ?: return "Aufbau"
        val allowedRates = AirohaPEQ.realtimeRates.mapNotNull { AirohaPEQ.rateIDs[it] }.toSet()
        if (blocks.size !in 1..allowedRates.size) return "${blocks.size} Blöcke"
        val rates = blocks.map { it.rateID }
        if (rates.toSet().size != rates.size || !allowedRates.containsAll(rates)) return "Raten $rates"
        for (b in blocks) {
            val n = if (b.shorts.isEmpty()) 0 else b.shorts[0].toInt()
            if (n !in 1..AirohaPEQ.MAX_BANDS || b.shorts.size != 3 + 10 * n) return "Bandzahl $n"
        }
        return null
    }
}
