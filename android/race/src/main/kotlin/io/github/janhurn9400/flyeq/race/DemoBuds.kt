package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Stand-in for the earbuds without Bluetooth: the app's demo mode, and the mock in the session tests.
 * Answers like the real AB1571AM buds did (live 2026-12-03); refuses anything the guard does not allow.
 * Mirror of FlyEQ/Sources/DemoBuds.swift and the MockBuds in RaceKit's tests.
 */
class DemoBuds(
    private val scope: CoroutineScope,
    private val replyDelayMillis: Long = 250,
    var chipName: String = "AB1571AM_Earbuds",
    /** Further NVKEY values (key → data), e.g. the factory curves. Unknown keys answer one 00 byte. */
    var nvkeys: Map<Int, ByteArray> = emptyMap(),
) : RaceTransport {
    private var listener: RaceTransport.Listener? = null
    var firmware = "V310.1.705.59"
    override var isReady = true
        private set

    var settings: ByteArray = hexBytes("0a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff")!!

    /** right 100 %, left 95 % charging, case 62 %, lid open */
    var info: ByteArray = bytesOf(0x09, 0x91, 0xAD, 0x63, 0x63, 0x21, 0x78, 0x1B, 0x00, 0x64, 0xDF, 0x3E, 0x85)

    /** Simulates firmware that acks but does not apply. */
    var ignoreSets = false

    /** Simulates no answer at all. */
    var silent = false

    /** Answers `0x0E03` with a non-zero status. */
    var rejectPEQ = false

    /** Split every answer in two chunks to exercise reassembly. */
    var splitReplies = false

    val written = mutableListOf<ByteArray>()

    /** NVKEYs written by the custom EQ slot frames, per bud (agent, partner); they start with the five presets. */
    private val defaultGroupList = le16(5) + (0 until 5).fold(ByteArray(0)) { acc, i -> acc + le16(1) + le16(0) + le16(0xE410 + i) }
    private val stored = listOf(mutableMapOf(PEQSlots.GROUP_LIST to defaultGroupList), mutableMapOf(PEQSlots.GROUP_LIST to defaultGroupList))
    private val partner = bytesOf(0x05, 0x04)

    /** The whole `0x0D00` answer, where it is more than the partner's address (the Max V3 TB). */
    var targets: ByteArray? = null

    /** What a key holds now on one bud (0 agent, 1 partner), written or given; and putting a value there. */
    fun value(key: Int, bud: Int): ByteArray? = stored[bud][key]
    fun store(key: Int, value: ByteArray, bud: Int) { stored[bud][key] = value }

    // What can go wrong with a write to one key (tests).
    var failWritesTo: Int? = null
    var failPartnerWritesTo: Int? = null
    /** Answers OK, but stores something else, once. */
    var garbleWritesTo: Int? = null
    /** So many reads of the music limiter are not answered, per cup. */
    val losesLimiter = intArrayOf(0, 0)
    /** So many of the second cup's answers with the music limiter are cut short. */
    var cutsLimiter = 0
    /** The link breaks right after this key was written. */
    var dropAfterWriteTo: Int? = null

    /** Puts a curve into slot 1 of both buds as Flycc would have saved it (for the demo list). */
    fun seedForeignSlot(bands: List<PEQBand> = listOf(PEQBand(60.0, 4.0, 0.8), PEQBand(3000.0, -2.0, 1.2), PEQBand(10000.0, 3.0, 0.9))) {
        val keys = PEQSlots.keys(0)
        val list = PEQSlots.groupList(stored[0].getValue(PEQSlots.GROUP_LIST), 0) ?: return
        for (bud in stored) {
            bud[keys.ui] = PEQSlots.uiData(bands)
            bud[keys.extra] = PEQSlots.extraData(0, bands.size)
            bud[keys.coef] = PEQSlots.coefficientData(bands)
            bud[PEQSlots.GROUP_LIST] = list
        }
    }

    /** No partner bud (only one bud connected): slot writes go to the agent only. */
    var single = false

    private val groupCount
        get() = stored[0][PEQSlots.GROUP_LIST]?.let { PEQSlots.parseGroupList(it)?.size }
            ?: (settings[DeviceSettings.EQ_PRESET_INDEX].toInt() shr 4 and 0x0F)
    private val selection get() = if (oldGroups != null) oldGroup else (settings[DeviceSettings.EQ_PRESET_INDEX].toInt() and 0x0F) + 1

    /** Groups in the old layout's list (the Max V3 TB), null on the others. */
    private val oldGroups get() = (stored[0][OldLayoutSlots.GROUP_LIST] ?: nvkeys[OldLayoutSlots.GROUP_LIST])?.let { PEQSlots.parseGroupList(it)?.size }
    private var oldGroup = 1

    /**
     * The Max's settings EQ byte: the groups in the list minus the hidden fourth one, and the selected index. With one
     * slot saved and playing that is 0x44; from group 6 on it reports index 0 (log of 2026-12-26).
     */
    private fun showOldGroup() {
        val groups = oldGroups ?: return
        settings[DeviceSettings.EQ_PRESET_INDEX] = ((groups - 1 shl 4) or if (oldGroup > 5) 0 else oldGroup - 1).toByte()
    }

    private fun select(index: Int) {
        if (oldGroups != null) {
            oldGroup = index
            return showOldGroup()
        }
        settings[DeviceSettings.EQ_PRESET_INDEX] = ((groupCount shl 4) or (index - 1)).toByte()
    }

    /** The answer of one bud to a slot frame (id, payload), null for anything else. */
    private fun slotAnswer(p: RacePacket, bud: Int): Pair<Int, ByteArray>? {
        val d = p.payload
        return when (p.id) {
            // The Max's second cup answers 2.
            RaceID.NVKEY_PREPARE -> p.id to bytesOf(if (bud == 1 && oldGroups != null) 2 else 1)
            RaceID.NVKEY_WRITE -> {
                val key = d.u16(0)
                when {
                    key == (if (bud == 0) failWritesTo else failPartnerWritesTo) -> return p.id to bytesOf(1)
                    key == garbleWritesTo -> {
                        garbleWritesTo = null
                        stored[bud][key] = d.copyOfRange(2, d.size).also { it[it.size - 1] = (it[it.size - 1].toInt() xor 1).toByte() }
                    }
                    else -> stored[bud][key] = d.copyOfRange(2, d.size)
                }
                if (key == OldLayoutSlots.GROUP_LIST && bud == 0) showOldGroup()
                if (key == dropAfterWriteTo) { disconnect(); return null }
                p.id to bytesOf(0)
            }
            RaceID.PEQ_GROUP_APPLY -> p.id to bytesOf(0)
            RaceID.NVKEY_READ -> {
                val value = stored[bud][d.u16(0)] ?: nvkeys[d.u16(0)] ?: if (d.u16(0) == ChipInfo.FIRMWARE_KEY) firmware.toByteArray() else bytesOf(0)
                val answer = le16(value.size) + value
                if (d.u16(0) == MusicLimiter.NVKEY) {
                    if (losesLimiter[1] > 0) { losesLimiter[1] -= 1; return null }
                    if (cutsLimiter > 0) { cutsLimiter -= 1; return p.id to answer.copyOf(500) }
                }
                p.id to answer
            }
            else -> null
        }
    }

    override fun attach(listener: RaceTransport.Listener) {
        this.listener = listener
    }

    private var transparencyGain = bytesOf(0, 0)

    override fun write(frame: ByteArray) {
        val verdict = OutgoingGuard.check(frame)
        if (!verdict.allowed) throw TransportException("blocked: ${verdict.reason}")
        if (!isReady) throw TransportException("not connected")
        written += frame
        val p = RaceFrame.decodeOrNull(frame) ?: return
        if (silent) return
        when (p.id) {
            RaceID.TARGETS -> return reply(targets ?: if (single) bytesOf(0) else partner, p.id)
            RaceID.EQ_CURRENT -> return if (TransparencyGain.isReadPayload(p.payload)) {
                reply(bytesOf(7, 0, 0) + transparencyGain, p.id)
            } else {
                reply(bytesOf(0, 0, 0, selection), p.id)
            }
            // Transparency level: echo the set like the real buds (TransparencyGain).
            TransparencyGain.ANC_ID -> {
                transparencyGain = p.payload.copyOfRange(2, 4)
                return reply(bytesOf(0, 0x0F) + transparencyGain + bytesOf(p.payload.u8(4), 2), p.id)
            }
            // Real answers of AB1571AM (shared/fixtures/sdk-queries.json).
            RaceID.BUILD_INFO -> return reply(hexBytes("006162313537785f65766b000000000000496f545f53444b5f666f725f42545f417564696f5f56332e31302e302e63343373705f5946595f310000000000000000323032362f30362f31352031353a30353a333920474d54202b30383a3030000000000000000000000000000000000000")!!, p.id)
            RaceID.AUDIO_LINK -> return reply(hexBytes("0000e022020002ffff00e80300")!!, p.id)
            RaceID.EQ_SELECT -> {
                select(p.payload.u8(2))
                return reply(bytesOf(0), p.id)
            }
            RaceID.RELAY -> {
                val inner = RaceFrame.decodeOrNull(p.payload.copyOfRange(2, p.payload.size)) ?: return
                val (id, payload) = slotAnswer(inner, 1) ?: return
                reply(bytesOf(0), p.id)
                return reply(p.payload.copyOfRange(0, 2) + RaceFrame.encode(RaceType.RESPONSE, id, payload), p.id, RaceType.INDICATION)
            }
            RaceID.NVKEY_PREPARE, RaceID.NVKEY_WRITE, RaceID.PEQ_GROUP_APPLY -> {
                val (id, payload) = slotAnswer(p, 0) ?: return
                return reply(payload, id)
            }
        }
        if (p.id == RaceID.NVKEY_READ && p.payload.size == 4) {
            val key = p.payload.u16(0)
            if (key == MusicLimiter.NVKEY && losesLimiter[0] > 0) { losesLimiter[0] -= 1; return }
            val value = when (key) {
                ChipInfo.NAME_KEY -> chipName.toByteArray()
                ChipInfo.FIRMWARE_KEY -> firmware.toByteArray()
                else -> stored[0][key] ?: nvkeys[key] ?: bytesOf(0)
            }
            reply(le16(value.size) + value, RaceID.NVKEY_READ)
            return
        }
        if (p.id == RaceID.PEQ_REALTIME) {
            reply(bytesOf(if (rejectPEQ) 1 else 0), RaceID.PEQ_REALTIME)
            return
        }
        if (p.id != RaceID.VENDOR || p.payload.isEmpty()) return
        when (p.payload.u8(0)) {
            VendorSub.INFO -> reply(info)
            VendorSub.SETTINGS -> {
                reply(settings)
                reply(bytesOf(0x0D, 0x04, 0x00))
            }
            VendorSub.SET -> {
                val id = p.payload.u8(1)
                val value = p.payload.u8(4)
                if (!ignoreSets) {
                    when {
                        id == SettingID.NOISE_CONTROL -> settings[DeviceSettings.NOISE_CONTROL_INDEX] = value.toByte()
                        // The Max answers OK but ignores the preset setting while group 6 or later plays.
                        id == SettingID.EQ_PRESET -> if (oldGroups == null || oldGroup <= 5) select(value + 1)
                        (BudsOption.of(id) != null || id == HeadsetColor.SETTING ||
                            ExtraSetting.TOGGLES.any { it.index == id }) && id < settings.size -> settings[id] = value.toByte()
                    }
                }
                reply(if (id == SettingID.EQ_PRESET) bytesOf(0x0F, id, 1, 0, 0, 0x51) else bytesOf(0x0F, id, 1, 0, 0))
            }
        }
    }

    /** A push from the buds, e.g. noise control changed on the bud: `0D 08 <mode>`. */
    fun push(payload: ByteArray) = reply(payload)

    fun disconnect() {
        isReady = false
        // The Max V3 TB forgets the level.
        if (TransparencyGain.forgetsLevel(ChipInfo(chipName), info)) transparencyGain = bytesOf(0, 0)
        listener?.onDisconnect()
    }

    fun reconnect() {
        isReady = true
        listener?.onReady()
    }

    private fun reply(payload: ByteArray, id: Int = RaceID.VENDOR, type: RaceType = RaceType.RESPONSE) {
        val frame = RaceFrame.encode(type, id, payload)
        scope.launch {
            if (replyDelayMillis > 0) delay(replyDelayMillis)
            val l = listener ?: return@launch
            if (splitReplies) {
                val cut = frame.size / 2
                l.onData(frame.copyOfRange(0, cut))
                l.onData(frame.copyOfRange(cut, frame.size))
            } else {
                l.onData(frame)
            }
        }
    }
}
