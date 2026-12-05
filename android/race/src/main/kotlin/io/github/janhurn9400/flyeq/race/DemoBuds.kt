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

    override fun attach(listener: RaceTransport.Listener) {
        this.listener = listener
    }

    override fun write(frame: ByteArray) {
        val verdict = OutgoingGuard.check(frame)
        if (!verdict.allowed) throw TransportException("blockiert: ${verdict.reason}")
        if (!isReady) throw TransportException("nicht verbunden")
        written += frame
        val p = RaceFrame.decodeOrNull(frame) ?: return
        if (silent) return
        if (p.id == RaceID.NVKEY_READ && p.payload.size == 4) {
            val key = p.payload.u16(0)
            val value = when (key) {
                ChipInfo.NAME_KEY -> chipName.toByteArray()
                ChipInfo.FIRMWARE_KEY -> "V310.1.705.59".toByteArray()
                else -> nvkeys[key] ?: bytesOf(0)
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
                        id == SettingID.EQ_PRESET -> settings[DeviceSettings.EQ_PRESET_INDEX] = (0x50 + value).toByte()
                        BudsOption.of(id) != null && id < settings.size -> settings[id] = value.toByte()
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
        listener?.onDisconnect()
    }

    fun reconnect() {
        isReady = true
        listener?.onReady()
    }

    private fun reply(payload: ByteArray, id: Int = RaceID.VENDOR) {
        val frame = RaceFrame.encode(RaceType.RESPONSE, id, payload)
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
