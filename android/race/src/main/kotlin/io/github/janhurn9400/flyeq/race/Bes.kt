package io.github.janhurn9400.flyeq.race

/**
 * BES2600 earbuds (HBluetooth app, issue #13) over BLE GATT: frames, replies and the guard. Mirror of RaceKit's `BES`
 * (CloneReads.swift), see docs/protocol.md → "BES2600 earbuds". What may be sent: four getters, the noise mode, and a
 * custom EQ within [Guard.checkEQ]. Vectors: shared/fixtures/bes-reads.json.
 */
object Bes {
    /** Primary GATT service (probable). TX = write, RX = notify. UUIDs from the issue #13 report and the app binary. */
    const val SERVICE_UUID = "01000100-0000-1000-8000-009078563412"
    const val TX_UUID = "03000300-0000-1000-8000-009278563412"
    const val RX_UUID = "02000200-0000-1000-8000-009178563412"
    const val TIMEOUT_MS = 3_000L

    /** Frame envelope: `A5 00 <len> <body>`, where len = body length + 1 (one byte at offset 2). */
    val PREFIX = byteArrayOf(0xA5.toByte(), 0x00)

    /** The getters. Body = command ID (u16 LE) + subcommand + `00 00`. */
    enum class Read(val cmd: Int, val sub: Int, val label: String) {
        SupportedFunctions(0x0105, 0x01, "Supported functions"),
        Battery(0x010F, 0x27, "Battery"),
        NoiseState(0x0141, 0x09, "Noise mode"),
        // The normal EQ (0x0131) is left out on purpose: both vendor apps send it to switch to the maker's EQ.
        CustomEq(0x0132, 0x10, "EQ (custom)");

        val frame: ByteArray get() = command(cmd, sub)
    }

    /** Wrap a command body in the `A5 00 <len>` envelope (no CRC). Mirrors the app's `getResultData:`. */
    fun frame(body: ByteArray): ByteArray {
        require(body.isNotEmpty()) { "empty body" }
        require(body.size + 1 <= 0xFF) { "body too long for a one-byte length field" }
        return PREFIX + byteArrayOf((body.size + 1).toByte()) + body
    }

    /** A getter body: command ID (u16 LE) + subcommand + `00 00` (no parameters), framed. */
    fun query(cmd: Int, sub: Int): ByteArray =
        frame(byteArrayOf((cmd and 0xFF).toByte(), (cmd shr 8).toByte(), sub.toByte(), 0x00, 0x00))

    /**
     * The exact bytes the app puts on the wire: `getResultData:` frame + one CRC byte (`assemblyData:`).
     * Mirrors HBluetooth, which appends `crc8_maxin…` over the whole `A5…` frame. See bes-findings.md.
     */
    fun command(cmd: Int, sub: Int): ByteArray {
        val f = query(cmd, sub)
        return f + byteArrayOf(crc8Maxim(f).toByte())
    }

    /**
     * CRC-8/MAXIM (Dallas/Maxim 1-Wire; reflected, right-shift step 0x8C, init 0). The app's `crc8_maxin…`.
     * Confirmed on a real BES2600IHC reply (issue #13): the battery answer's last byte equals this CRC.
     */
    fun crc8Maxim(data: ByteArray): Int {
        var crc = 0
        for (b in data) {
            crc = crc xor (b.toInt() and 0xFF)
            repeat(8) { crc = if (crc and 1 != 0) (crc ushr 1) xor 0x8C else crc ushr 1 }
        }
        return crc and 0xFF
    }

    /** A reply is valid when its last byte is the CRC-8/MAXIM of everything before it. */
    fun replyCrcValid(reply: ByteArray): Boolean {
        if (reply.size < 2) return false
        return (reply.last().toInt() and 0xFF) == crc8Maxim(reply.copyOf(reply.size - 1))
    }

    /**
     * Switches of the earbuds: `<cmd> 01 <sub> 00 01 <value>`. The current values are in the `SupportedFunctions` reply
     * ([State]). Noise mode: approved 2026-12-28, after a tester confirmed all three modes. The others wait for their
     * approval and are only shown.
     */
    enum class Setting(private val cmd: Int, private val sub: Int, internal val values: IntRange, internal val isApproved: Boolean) {
        NOISE(0x12, 0x39, 0..2, true),
        WEAR_DETECTION(0x15, 0x43, 0..1, false),
        GAME_MODE(0x16, 0x07, 0..1, false);

        internal fun frame(value: Int): ByteArray = withCrc(
            frame(byteArrayOf(cmd.toByte(), 0x01, sub.toByte(), 0x00, 0x01, value.toByte())))
    }

    /** Noise modes by their value on the wire. */
    internal val noiseModes = listOf(NoiseControl.OFF, NoiseControl.ANC, NoiseControl.TRANSPARENCY)

    /**
     * What the `SupportedFunctions` reply says: the levels and the state of the switches. Offsets from the Phoenix app;
     * noise off, wear detection on and 100/100/100 fit the tester's earbuds (2026-12-28).
     */
    data class State(val battery: io.github.janhurn9400.flyeq.race.Battery, val noise: NoiseControl?, val wearDetection: Boolean?, val gameMode: Boolean?) {
        companion object {
            fun parse(reply: ByteArray): State? {
                fun u8(i: Int) = reply[i].toInt() and 0xFF
                if (reply.size < 19 || !replyCrcValid(reply) || u8(2) != reply.size - 3 || u8(3) != 0x05 || u8(4) != 0x02 ||
                    (u8(7) shl 8 or u8(8)) != reply.size - 10) return null
                fun has(bit: Int) = u8(9) shr bit and 1 == 1
                fun isOn(at: Int) = when (u8(at)) { 0 -> false; 1 -> true; else -> null }
                fun level(at: Int) = (u8(at) and 0x7F).let { if (it <= 100) it else 0 }
                return State(
                    Battery.of(right = level(11), left = level(10), case = level(12), flags = 0),
                    noise = if (has(0)) noiseModes.getOrNull(u8(13)) else null,
                    wearDetection = if (has(2)) isOn(15) else null,
                    gameMode = if (has(3)) isOn(16) else null,
                )
            }
        }
    }

    internal fun withCrc(frame: ByteArray): ByteArray = frame + crc8Maxim(frame).toByte()

    /** Unmasks (or masks) a frame, see [BesChannel]. */
    internal fun masked(frame: ByteArray, key: Int) = ByteArray(frame.size) { (frame[it].toInt() xor key).toByte() }

    /** Whether [frame] answers [command]: the same command with `02`. The battery comes as `21 01`, asked for or not. */
    internal fun isReply(frame: ByteArray, command: ByteArray): Boolean {
        if (frame.size <= 4 || command.size <= 4) return false
        return if (command.contentEquals(Read.Battery.frame)) frame[3].toInt() == 0x21
        else frame[3] == command[3] && frame[4].toInt() == 0x02
    }

    object Guard {
        /** Read-only allowlist: exactly the four getter frames, nothing else. */
        fun check(frame: ByteArray): Boolean = Read.entries.any { it.frame.contentEquals(frame) }

        /** Everything that may go to BES earbuds: getters, approved switches, and EQs checked against the saved one. */
        internal fun allows(frame: ByteArray, original: ByteArray?): Boolean =
            check(frame) || checkSetting(frame) ||
                (original != null && (checkWriteBack(frame, original) || checkEQ(frame, original)))

        /** The approved switches, every byte fixed but the value. */
        fun checkSetting(frame: ByteArray): Boolean =
            Setting.entries.any { s -> s.isApproved && s.values.any { s.frame(it).contentEquals(frame) } }

        /** Approved 2026-12-27: the custom EQ exactly as [reply], read from these earbuds, holds it. */
        fun checkWriteBack(frame: ByteArray, reply: ByteArray): Boolean = setFrame(reply)?.contentEquals(frame) == true

        /**
         * Approved for the app on iPhone and Mac 2026-12-28, on Android 2026-12-29: a custom EQ with values of our own,
         * checked against [backup], the earbuds' own EQ. Exactly ten peak bands within the ranges below, a total gain
         * that only goes down, and no frequency louder than the loudest one of the backup.
         */
        fun checkEQ(frame: ByteArray, backup: ByteArray): Boolean {
            val was = tunable(backup) ?: return false
            if (frame.size != 181 || !replyCrcValid(frame) || !frame.copyOf(8).contentEquals(EQ_HEADER)) return false
            val eq = parsePayload(frame.copyOfRange(8, frame.size - 1)) ?: return false
            return eq.bands.size == BAND_COUNT && eq.bands.all(::inRange) &&
                eq.gainLeft >= MIN_TOTAL_GAIN && eq.gainRight >= MIN_TOTAL_GAIN &&
                eq.gainLeft <= was.gainLeft && eq.gainRight <= was.gainRight &&
                kotlin.math.abs((was.gainLeft - eq.gainLeft) - (was.gainRight - eq.gainRight)) < 0.01f &&
                eq.peakDB + eq.gainLeft <= was.peakDB + was.gainLeft + 0.05
        }

        private val EQ_HEADER = byteArrayOf(0xA5.toByte(), 0x00, 0xB2.toByte(), 0x33, 0x01, 0x15, 0x00, 0xAC.toByte())
    }

    private const val BAND_COUNT = 10
    private const val MIN_TOTAL_GAIN = -5f // the lowest HBluetooth offers
    private fun inRange(b: EqBand) = b.type == 1 && b.gain in -12f..12f && b.frequency in 20f..20000f && b.q in 0.3f..5f

    /** The custom EQ of [reply] when FlyEQ can build on it: ten peak bands and values inside the ranges above. */
    internal fun tunable(reply: ByteArray): Eq? = parseEq(reply)?.takeIf { eq ->
        reply[3].toInt() == 0x32 && eq.bands.size == BAND_COUNT && eq.bands.all(::inRange) &&
            minOf(eq.gainLeft, eq.gainRight) >= MIN_TOTAL_GAIN && maxOf(eq.gainLeft, eq.gainRight) <= -MIN_TOTAL_GAIN
    }

    /** An EQ to send: the reply the earbuds give once they took it, and how much of the change fits (1 = all of it). */
    internal class Tuned(val reply: ByteArray, val share: Double)

    /**
     * The EQ of [backup] with [changes] on top, fitted into the ten bands. The total gain goes down far enough that no
     * frequency gets louder than the loudest one was. When that takes more than the total gain can do, the changes are
     * scaled down together. Without changes it is the backup, byte for byte.
     */
    internal fun tuned(backup: ByteArray, changes: List<PEQBand>): Tuned? {
        val was = tunable(backup) ?: return null
        if (changes.none { it.gain != 0.0 }) return Tuned(backup, 1.0)
        val base = was.responseDB
        val change = AirohaPEQ.responseDB(changes, PEQFit.grid)
        val room = (minOf(was.gainLeft, was.gainRight) - MIN_TOTAL_GAIN).toDouble()
        var share = 1.0
        while (share > 0.04) {
            val target = DoubleArray(base.size) { base[it] + share * change[it] }
            if (target.max() - was.peakDB <= room) {
                val reply = fitted(backup, was, target)
                if (setFrame(reply)?.let { Guard.checkEQ(it, backup) } == true) return Tuned(reply, share)
            }
            share -= 0.05
        }
        return null
    }

    private fun fitted(backup: ByteArray, was: Eq, target: DoubleArray): ByteArray {
        val best = listOf(was.peqBands, null).map { PEQFit.fit(target, BAND_COUNT, it, 120) }.minBy { PEQFit.rmsError(it, target) }
        fun rounded(v: Double, steps: Double) = (Math.round(v * steps) / steps).toFloat()
        val bands = best.sortedBy { it.frequency }.map {
            EqBand(1, rounded(it.gain, 10.0).coerceIn(-12f, 12f), rounded(it.frequency, 1.0).coerceIn(20f, 20000f),
                rounded(it.q, 100.0).coerceIn(0.3f, 5f))
        }
        val now = Eq(0f, 0f, bands)
        // The fit ignores the overall level: bring it back, then stay under the old peak.
        val response = now.responseDB
        val ear = PEQFit.grid.indices.filter { PEQFit.grid[it] in 100.0..10000.0 }.map { target[it] - response[it] }
        val level = minOf(0.0, ear.average(), was.peakDB - now.peakDB)
        val down = (kotlin.math.floor(level * 10) / 10).toFloat()
        val payload = java.nio.ByteBuffer.allocate(12 + 16 * bands.size).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        payload.putFloat(was.gainLeft + down).putFloat(was.gainRight + down).putInt(bands.size)
        for (b in bands) payload.putInt(b.type).putFloat(b.gain).putFloat(b.frequency).putFloat(b.q)
        return withCrc(backup.copyOf(9) + payload.array())
    }

    /**
     * The set command that makes the earbuds report [reply]: `33 01 15 <payload length u16 BE> <payload>`, the payload
     * byte for byte. Null for anything but a custom EQ reply. [Guard] decides whether it may go out.
     */
    internal fun setFrame(reply: ByteArray): ByteArray? {
        val eq = parseEq(reply) ?: return null
        if (reply[3].toInt() != 0x32 || eq.bands.isEmpty()) return null
        val payload = reply.copyOfRange(9, reply.size - 1)
        val body = byteArrayOf(0x33, 0x01, 0x15, (payload.size shr 8).toByte(), payload.size.toByte()) + payload
        return if (body.size + 1 <= 0xFF) withCrc(frame(body)) else null
    }

    /**
     * Mirror of HBluetooth's `getDeviceElectricityModelWithData:`: offsets 8/9/10, each masked with `0x7f` =
     * left/right/case. The top bit's meaning is unknown (likely charging), so charging is reported false for now.
     * Confirmed on a real BES2600IHC reply (issue #13): `A5 00 09 21 01 00 00 03 64 64 64 E7` -> 100/100/100,
     * and the trailing `E7` is the frame's CRC-8/MAXIM.
     */
    fun parseBattery(data: ByteArray): CloneBattery? {
        if (data.size < 11) return null
        fun level(i: Int): CloneBatteryLevel {
            val pct = data[i].toInt() and 0x7F
            return if (pct <= 100) CloneBatteryLevel(pct, false) else CloneBatteryLevel(null, false)
        }
        return CloneBattery(level(8), level(9), level(10))
    }

    /** The EQ as the earbuds report it. `type` was 1 in every reply so far, probably a peak filter. */
    data class EqBand(val type: Int, val gain: Float, val frequency: Float, val q: Float)
    data class Eq(val gainLeft: Float, val gainRight: Float, val bands: List<EqBand>) {
        internal val peqBands: List<PEQBand>
            get() = bands.map { PEQBand(it.frequency.toDouble(), it.gain.toDouble(), it.q.toDouble()) }

        /** The bands on [PEQFit.grid], without the total gain. Assumes the usual peak filter (RBJ, 48 kHz). */
        internal val responseDB: DoubleArray get() = AirohaPEQ.responseDB(peqBands, PEQFit.grid)
        internal val peakDB: Double get() = responseDB.max()

        /** The EQ as FlyEQ's factory tuning for these earbuds: what own EQs build on and what the curves show. */
        val stockCurve: StockCurve
            get() = StockCurve(peqBands.map { band ->
                val c = AirohaPEQ.biquad(band, 48000.0)
                StockCurve.Stage(c[0] / c[3], c[1] / c[3], c[2] / c[3], c[4] / c[3], c[5] / c[3])
            }, Math.pow(10.0, minOf(gainLeft, gainRight) / 20.0), 48000.0)
    }

    /** Reply to the two EQ getters, see RaceKit `BES.parseEQ`. Null unless checksum, lengths and band count fit. */
    fun parseEq(data: ByteArray): Eq? {
        val head = 9
        fun u8(i: Int) = data[i].toInt() and 0xFF
        if (data.size <= head + 12 || u8(0) != 0xA5 || u8(1) != 0 || u8(2) != data.size - 3) return null
        if (!replyCrcValid(data) || (u8(3) != 0x31 && u8(3) != 0x32) || u8(4) != 0x02) return null
        val size = data.size - head - 1
        if ((u8(7) shl 8 or u8(8)) != size) return null
        return parsePayload(data.copyOfRange(head, head + size))
    }

    private fun parsePayload(payload: ByteArray): Eq? {
        val fixed = 12
        val size = payload.size
        if (size <= fixed) return null
        val b = java.nio.ByteBuffer.wrap(payload).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        val count = (size - fixed) / 16
        if (b.getInt(8) != count || size != fixed + 16 * count) return null
        val bands = List(count) { n ->
            val at = fixed + 16 * n
            EqBand(b.getInt(at), b.getFloat(at + 4), b.getFloat(at + 8), b.getFloat(at + 12))
        }
        val eq = Eq(b.getFloat(0), b.getFloat(4), bands)
        val numbers = listOf(eq.gainLeft, eq.gainRight) + bands.flatMap { listOf(it.gain, it.frequency, it.q) }
        return eq.takeIf { numbers.all { x -> x.isFinite() } }
    }

    /** GATT shows the BES service: the read test may be offered. Sends nothing. */
    fun canProbe(uuids: List<String>?): Boolean {
        val set = uuids?.map(UnknownDevice::normalizedUUID)?.toSet() ?: return false
        return UnknownDevice.normalizedUUID(SERVICE_UUID) in set
    }
}
