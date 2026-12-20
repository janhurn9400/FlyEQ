package io.github.janhurn9400.flyeq.race

/**
 * BES2600 clones (HBluetooth app, issue #13): read-only support over BLE GATT. Mirror of RaceKit's `BES`
 * (CloneReads.swift). Built from static findings in the decrypted HBluetooth binary (bes-lab/bes-findings.md); every
 * value here is probable, NOT verified on real BES buds, and no real response frame has been captured yet. Only
 * getter/query commands are ever built; the noise and EQ setters are deliberately left out (CLAUDE.md hard rules 3,
 * 6, 7). Its own guard, like [OutgoingGuard] for RACE. Vectors: shared/fixtures/bes-reads.json.
 */
object Bes {
    /** Primary GATT service (probable). TX = write, RX = notify. UUIDs from the issue #13 report and the app binary. */
    const val SERVICE_UUID = "01000100-0000-1000-8000-009078563412"
    const val TX_UUID = "03000300-0000-1000-8000-009278563412"
    const val RX_UUID = "02000200-0000-1000-8000-009178563412"
    const val TIMEOUT_MS = 3_000L

    /** Frame envelope: `A5 00 <len> <body>`, where len = body length + 1 (one byte at offset 2). */
    val PREFIX = byteArrayOf(0xA5.toByte(), 0x00)

    /** The only commands ever sent: state getters. Body = command ID (u16 LE) + subcommand + `00 00`. */
    enum class Read(val cmd: Int, val sub: Int, val label: String) {
        SupportedFunctions(0x0105, 0x01, "Supported functions"),
        Battery(0x010F, 0x27, "Battery"),
        NoiseState(0x0141, 0x09, "Noise mode"),
        NormalEq(0x0131, 0x14, "EQ (normal)"),
        CustomEq(0x0132, 0x10, "EQ (custom)");

        val frame: ByteArray get() = query(cmd, sub)
    }

    /** Wrap a command body in the `A5 00 <len>` envelope. */
    fun frame(body: ByteArray): ByteArray {
        require(body.isNotEmpty()) { "empty body" }
        require(body.size + 1 <= 0xFF) { "body too long for a one-byte length field" }
        return PREFIX + byteArrayOf((body.size + 1).toByte()) + body
    }

    /** A getter: command ID (u16 LE) + subcommand + `00 00` (no parameters). */
    fun query(cmd: Int, sub: Int): ByteArray =
        frame(byteArrayOf((cmd and 0xFF).toByte(), (cmd shr 8).toByte(), sub.toByte(), 0x00, 0x00))

    /** Read-only allowlist: exactly the five getter frames, nothing else. */
    object Guard {
        fun check(frame: ByteArray): Boolean = Read.entries.any { it.frame.contentEquals(frame) }
    }

    /**
     * Mirror of HBluetooth's `getDeviceElectricityModelWithData:`: offsets 8/9/10, each masked with `0x7f` =
     * left/right/case. The top bit's meaning is unknown (likely charging), so charging is reported false for now.
     * UNVERIFIED against a real frame; kept identical to the app parser so a captured reply can confirm it.
     */
    fun parseBattery(data: ByteArray): CloneBattery? {
        if (data.size < 11) return null
        fun level(i: Int): CloneBatteryLevel {
            val pct = data[i].toInt() and 0x7F
            return if (pct <= 100) CloneBatteryLevel(pct, false) else CloneBatteryLevel(null, false)
        }
        return CloneBattery(level(8), level(9), level(10))
    }

    /** GATT shows the BES service: the read test may be offered. Sends nothing. */
    fun canProbe(uuids: List<String>?): Boolean {
        val set = uuids?.map(UnknownDevice::normalizedUUID)?.toSet() ?: return false
        return UnknownDevice.normalizedUUID(SERVICE_UUID) in set
    }
}
