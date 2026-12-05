package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.util.UUID

// State and commands for one pair of buds. Mirror of RaceKit/BudsSession.swift, UI-free.

/** Byte pipe to the buds: RFCOMM on the phone, a mock in tests, demo buds without Bluetooth. */
interface RaceTransport {
    /** Called once the link can send, with raw received bytes (may hold partial or several frames), and on loss. */
    fun attach(listener: Listener)
    val isReady: Boolean

    /** Sends one complete frame. Implementations must refuse frames the guard does not allow. */
    fun write(frame: ByteArray)

    interface Listener {
        fun onReady()
        fun onData(bytes: ByteArray)
        fun onDisconnect()
    }
}

class TransportException(message: String) : Exception(message)

sealed class BudsError(message: String) : Exception(message) {
    object NotConnected : BudsError("nicht verbunden")
    class Blocked(val reason: String) : BudsError("blockiert: $reason")
    object Timeout : BudsError("keine Antwort")
    object Rejected : BudsError("abgelehnt")
    class VerificationFailed(val what: String) : BudsError(what)

    /** The buds report a chip the write commands were not verified on; the session stays read only. */
    class UnverifiedChip(val chip: String) : BudsError("Chip $chip nicht verifiziert")
}

/** What the buds report about themselves (NVKEY `0x1002` chip name, `0xFC06` firmware, read only). */
data class ChipInfo(val name: String, val firmware: String? = null) {
    /** Writes are allowed only for a verified family. */
    val isVerified: Boolean get() = VERIFIED_FAMILIES.any { name.uppercase().startsWith(it) }

    /** Short form for the UI, e.g. "AB1571AM" from "AB1571AM_Earbuds". */
    val shortName: String get() = name.split("_").first()

    companion object {
        const val NAME_KEY = 0x1002
        const val FIRMWARE_KEY = 0xFC06

        /** Chip families whose write commands were verified on real buds (AB1571AM; Flycc treats AB157x alike). */
        val VERIFIED_FAMILIES = listOf("AB157")

        fun text(bytes: ByteArray): String? {
            val trimmed = bytes.takeWhile { it.toInt() != 0 }
            if (trimmed.isEmpty() || !trimmed.all { it in 0x20..0x7E }) return null
            return String(trimmed.toByteArray(), Charsets.US_ASCII)
        }
    }
}

data class LogEntry(val time: Long, val direction: Direction, val text: String, val bytes: ByteArray) {
    enum class Direction { TX, RX, INFO }

    val id: String = UUID.randomUUID().toString()
}

/** How far this session may write: verified chip, another chip with the Flycc layout (experimental), or read only. */
enum class WriteAccess { VERIFIED, EXPERIMENTAL, READ_ONLY }

data class BudsState(
    val isReady: Boolean = false,
    val battery: Battery? = null,
    val settings: DeviceSettings? = null,
    /** Chip name and firmware, read once per connection before anything is written. */
    val chip: ChipInfo? = null,
    /** Set when the chip could not be read; writes stay blocked then as well. */
    val chipUnknown: Boolean = false,
    /** The custom EQ curve currently on the buds (sent with `0x0E03`), null while a preset is active. */
    val customEQ: List<PEQBand>? = null,
    /** The four custom EQ slots stored on the buds, null until read on this connection. */
    val customSlots: List<CustomSlot>? = null,
) {
    val noiseControl: NoiseControl? get() = settings?.noiseControl
    val eqPreset: EQPreset? get() = settings?.eqPreset

    /** The selected EQ group (1–5 factory presets, 6+ custom slots). */
    val eqSelection: Int? get() = settings?.eqSelection

    val writeAccess: WriteAccess
        get() {
            val chip = chip ?: return WriteAccess.READ_ONLY
            if (chip.isVerified) return WriteAccess.VERIFIED
            return if (settings?.looksLikeFlycc == true) WriteAccess.EXPERIMENTAL else WriteAccess.READ_ONLY
        }
}

/**
 * One pair of buds. All state changes run on [scope] (the main thread in the app), so the state needs no locks.
 * Transport callbacks may come from any thread; they are moved onto [scope].
 */
class BudsSession(
    private val transport: RaceTransport,
    private val scope: CoroutineScope,
    /** Re-read settings this often while connected (buds go quiet when idle). 0 = off. */
    var keepAliveMillis: Long = 30_000,
    var requestTimeoutMillis: Long = 3_000,
    /** Where the PEQ maths runs (off the main thread in the app). */
    private val compute: kotlin.coroutines.CoroutineContext = Dispatchers.Default,
) {
    private val _state = MutableStateFlow(BudsState())
    val state: StateFlow<BudsState> = _state.asStateFlow()
    private val _log = MutableStateFlow<List<LogEntry>>(emptyList())
    val log: StateFlow<List<LogEntry>> = _log.asStateFlow()
    var logLimit = 500

    /** Called each time the link is ready and the first refresh finished (also after reconnects). */
    var onConnected: (() -> Unit)? = null

    /** Messages the buds sent on their own (nothing was waiting for them), newest last. */
    val unsolicited = ArrayDeque<Pair<Long, FlyccMessage>>()

    private val stream = RaceStream()

    private class Waiter(val match: (FlyccMessage) -> Boolean, val result: CompletableDeferred<FlyccMessage>)

    private val waiters = mutableListOf<Waiter>()
    private var keepAlive: Job? = null
    private var refreshTask: Deferred<Unit>? = null
    private var batteryTask: Deferred<Unit>? = null
    private var chipTask: Deferred<Unit>? = null

    /** NVKEY answers do not name their key, so NVKEY reads run one after another (never two in flight). */
    private val nvkeyLock = Mutex()

    init {
        transport.attach(object : RaceTransport.Listener {
            override fun onReady() { scope.launch { linkReady() } }
            override fun onData(bytes: ByteArray) { scope.launch { receive(bytes) } }
            override fun onDisconnect() { scope.launch { linkLost() } }
        })
        if (transport.isReady) scope.launch { linkReady() }
    }

    // ---- Public API

    /** Reads device info (incl. battery) and all settings, as Flycc does on connect. Concurrent calls share one read. */
    suspend fun refresh() {
        refreshTask?.let { return it.await() }
        val task = scope.async {
            ensureChip()
            readBattery()
            readSettings()
            Unit
        }
        refreshTask = task
        try { task.await() } finally { if (refreshTask === task) refreshTask = null }
    }

    /** Reads only the device info (battery levels and the case lid). Concurrent calls share one read. */
    suspend fun readBattery() {
        batteryTask?.let { return it.await() }
        val task = scope.async {
            val info = request(FlyccCommand.requestInfo()) { it is FlyccMessage.Info } as FlyccMessage.Info
            FlyccMessage.batteryFromInfo(info.data)?.let { b -> _state.update { it.copy(battery = b) } }
            Unit
        }
        batteryTask = task
        try { task.await() } finally { if (batteryTask === task) batteryTask = null }
    }

    suspend fun readSettings(): DeviceSettings {
        val msg = request(FlyccCommand.requestSettings()) { it is FlyccMessage.Settings } as FlyccMessage.Settings
        _state.update { it.copy(settings = msg.settings) }
        return msg.settings
    }

    /** Reads the chip once per connection; concurrent callers share one read. */
    private suspend fun ensureChip() {
        val s = _state.value
        if (s.chip != null || s.chipUnknown) return
        chipTask?.let { return it.await() }
        val task = scope.async { readChip() }
        chipTask = task
        try { task.await() } finally { if (chipTask === task) chipTask = null }
    }

    /** Reads chip name and firmware (both read only). A failure leaves the session read only. */
    private suspend fun readChip() {
        try {
            val name = ChipInfo.text(readNVKey(ChipInfo.NAME_KEY)) ?: throw BudsError.Rejected
            val firmware = runCatching { ChipInfo.text(readNVKey(ChipInfo.FIRMWARE_KEY)) }.getOrNull()
            val info = ChipInfo(name, firmware)
            _state.update { it.copy(chip = info, chipUnknown = false) }
            append(LogEntry.Direction.INFO, "Chip ${info.name}, Firmware ${info.firmware ?: "?"}" +
                if (info.isVerified) "" else " (nicht verifiziert)")
        } catch (_: BudsError.Timeout) {
            // No answer (yet): leave it open, the next refresh or write asks again.
            append(LogEntry.Direction.INFO, "Chip noch nicht gelesen (keine Antwort)")
        } catch (e: BudsError.NotConnected) {
            throw e
        } catch (_: Exception) {
            _state.update { it.copy(chipUnknown = true) }
            append(LogEntry.Direction.INFO, "Chip nicht lesbar, nur lesen")
        }
    }

    /** Writes go to a verified chip, or experimentally to another chip whose settings have the Flycc layout. */
    internal suspend fun checkWritable() {
        ensureChip()
        val s = _state.value
        if (s.chip == null && !s.chipUnknown) throw BudsError.Timeout // no answer; not a verdict on the chip
        val chip = s.chip ?: throw BudsError.UnverifiedChip("unbekannt")
        if (chip.isVerified) return
        if (s.settings == null) runCatching { readSettings() }
        if (_state.value.settings?.looksLikeFlycc != true) throw BudsError.UnverifiedChip(chip.shortName)
    }

    /** Sets noise control and verifies it by reading the settings back. */
    suspend fun setNoiseControl(value: NoiseControl) {
        checkWritable()
        setAndVerify(FlyccCommand.set(value), SettingID.NOISE_CONTROL, value.logName) { it.noiseControl == value }
    }

    /**
     * Sets the EQ preset and verifies it by reading the settings back. Replaces an active custom EQ: if the buds
     * still report the same preset, it switches via a neighbour so the firmware reloads it.
     */
    suspend fun setEQPreset(value: EQPreset) {
        checkWritable()
        if (_state.value.customEQ != null && _state.value.settings?.eqPreset == value) {
            val all = EQPreset.entries
            val other = all[(all.indexOf(value) + 1) % all.size]
            setAndVerify(FlyccCommand.set(other), SettingID.EQ_PRESET, other.displayName) { it.eqPreset == other }
        }
        setAndVerify(FlyccCommand.set(value), SettingID.EQ_PRESET, value.displayName) { it.eqPreset == value }
        _state.update { it.copy(customEQ = null) }
    }

    /** Sets a further setting and verifies it by reading back. Refused unless approved in [OutgoingGuard]. */
    suspend fun setOption(option: BudsOption, value: Int) {
        checkWritable()
        if (value !in option.values) throw BudsError.Rejected
        setAndVerify(FlyccCommand.set(option, value), option.raw, "${option.logName} → $value") { it.value(option) == value }
    }

    /** Sends a custom EQ curve (`0x0E03`, RAM only, replaces the preset curve) and waits for status 00. */
    suspend fun setCustomEQ(bands: List<PEQBand>, masterGain: Double = 0.0) {
        checkWritable()
        val frame = withContext(compute) { FlyccCommand.realtimePEQ(bands, masterGain) }
        val ack = request(frame) { it is FlyccMessage.PeqAck } as FlyccMessage.PeqAck
        if (!ack.ok) throw BudsError.Rejected
        _state.update { it.copy(customEQ = bands) }
    }

    /** Reads a preset's factory tuning (NVKEY `0xE410 + preset`, `0x0A00`, read only). */
    suspend fun readStockCurve(preset: EQPreset): StockCurve =
        StockCurve.parse(readNVKey(StockCurve.NVKEY_BASE + preset.raw)) ?: throw BudsError.Rejected

    /** Forgets the custom curve marker (after another app or the buds changed the EQ). */
    fun clearCustomEQ() {
        _state.update { it.copy(customEQ = null) }
    }

    // ---- Internals

    /** One NVKEY read (`0x0A00`), queued behind any other NVKEY read. */
    suspend fun readNVKey(key: Int, timeoutMillis: Long? = null): ByteArray = nvkeyLock.withLock {
        val msg = request(FlyccCommand.requestNVKey(key), timeoutMillis) { it is FlyccMessage.NvkeyValue }
        (msg as FlyccMessage.NvkeyValue).value
    }

    private suspend fun setAndVerify(frame: ByteArray, setting: Int, label: String, check: (DeviceSettings) -> Boolean) {
        val ack = request(frame) { it is FlyccMessage.SetAck && it.setting == setting } as FlyccMessage.SetAck
        if (!ack.ok) throw BudsError.Rejected
        val after = readSettings()
        if (!check(after)) throw BudsError.VerificationFailed("$label nicht übernommen")
    }

    /** Sends [frame] and waits for the first message that [match]es. Must run on [scope]'s thread. */
    suspend fun request(frame: ByteArray, timeoutMillis: Long? = null, match: (FlyccMessage) -> Boolean): FlyccMessage {
        val waiter = Waiter(match, CompletableDeferred())
        waiters += waiter
        try {
            send(frame)
            return withTimeout(timeoutMillis ?: requestTimeoutMillis) { waiter.result.await() }
        } catch (_: TimeoutCancellationException) {
            throw BudsError.Timeout
        } finally {
            waiters.remove(waiter)
        }
    }

    private fun send(frame: ByteArray) {
        val verdict = OutgoingGuard.check(frame)
        if (!verdict.allowed) throw BudsError.Blocked(verdict.reason)
        try {
            transport.write(frame)
        } catch (e: TransportException) {
            throw if (e.message?.startsWith("blockiert") == true) BudsError.Blocked(e.message!!) else BudsError.NotConnected
        } catch (_: Exception) {
            throw BudsError.NotConnected
        }
        append(LogEntry.Direction.TX, RaceFrame.decodeOrNull(frame)?.let(::describe) ?: "?", frame)
    }

    private fun receive(chunk: ByteArray) {
        for (item in stream.feed(chunk)) {
            when (item) {
                is StreamItem.Packet -> {
                    val p = item.packet
                    val msg = FlyccMessage.of(p)
                    append(LogEntry.Direction.RX, describe(p), p.bytes)
                    apply(msg)
                    val w = waiters.firstOrNull { it.match(msg) }
                    if (w != null) {
                        waiters.remove(w)
                        w.result.complete(msg)
                    } else {
                        unsolicited.addLast(System.currentTimeMillis() to msg)
                        while (unsolicited.size > 50) unsolicited.removeFirst()
                    }
                }
                is StreamItem.Junk -> append(LogEntry.Direction.RX, "Kein vollständiger RACE-Frame", item.bytes)
                is StreamItem.Incomplete -> append(LogEntry.Direction.RX, "Kein vollständiger RACE-Frame", item.bytes)
            }
        }
    }

    private fun apply(msg: FlyccMessage) {
        when (msg) {
            is FlyccMessage.BatteryMsg -> _state.update { it.copy(battery = msg.battery) }
            is FlyccMessage.Settings -> _state.update { it.copy(settings = msg.settings) }
            // Pushed when changed on the bud itself; re-read to keep the whole state consistent.
            is FlyccMessage.NoiseControlChanged -> scope.launch { runCatching { readSettings() } }
            // Lid opened or closed (or buds in/out of the case): the push carries no levels, so read them.
            is FlyccMessage.StatusEvent -> if (msg.event == CASE_EVENT) scope.launch { runCatching { readBattery() } }
            else -> {}
        }
    }

    private fun linkReady() {
        _state.update { it.copy(isReady = true) }
        stream.reset()
        append(LogEntry.Direction.INFO, "Verbunden")
        scope.launch {
            // Right after connecting the buds sometimes miss the first request; try the initial read a few times.
            for (attempt in 0 until 3) {
                try {
                    refresh()
                    break
                } catch (_: Exception) {
                    if (attempt >= 2 || !_state.value.isReady) break
                    delay(600)
                }
            }
            if (_state.value.isReady) onConnected?.invoke()
        }
        keepAlive?.cancel()
        val interval = keepAliveMillis
        if (interval <= 0) return
        keepAlive = scope.launch {
            while (isActive) {
                delay(interval)
                if (!_state.value.isReady) return@launch
                runCatching { readSettings() }
            }
        }
    }

    private fun linkLost() {
        // Custom curve unknown after a reconnect (RAM only), other buds may connect next.
        _state.update {
            it.copy(isReady = false, customEQ = null, customSlots = null, chip = null, chipUnknown = false)
        }
        keepAlive?.cancel()
        append(LogEntry.Direction.INFO, "Verbindung getrennt")
        for (w in waiters.toList()) w.result.completeExceptionally(BudsError.NotConnected)
        waiters.clear()
    }

    private fun append(dir: LogEntry.Direction, text: String, bytes: ByteArray = ByteArray(0)) {
        _log.update { (it + LogEntry(System.currentTimeMillis(), dir, text, bytes)).takeLast(logLimit) }
    }

    companion object {
        /** Status event `0D 06`: case lid / case state changed (sonabud). */
        const val CASE_EVENT = 0x06

        fun describe(p: RacePacket): String {
            val prefix = "${p.type.shortName} 0x%04X".format(p.id)
            val d = p.payload
            if (p.type == RaceType.COMMAND && p.id == RaceID.VENDOR && d.size >= 5 && d.u8(0) == VendorSub.SET) {
                val v = d.u8(4)
                return when (d.u8(1)) {
                    SettingID.NOISE_CONTROL -> "$prefix Noise Control → ${NoiseControl.of(v)?.logName ?: v}"
                    SettingID.EQ_PRESET -> "$prefix EQ-Preset → ${EQPreset.of(v)?.displayName ?: v}"
                    else -> BudsOption.of(d.u8(1))?.let { "$prefix ${it.logName} → $v" }
                        ?: "$prefix Setting 0x%02X → $v".format(d.u8(1))
                }
            }
            if (p.type == RaceType.COMMAND) {
                if (p.id == RaceID.VENDOR && d.isNotEmpty()) {
                    when (d.u8(0)) {
                        VendorSub.INFO -> return "$prefix Geräteinfo abfragen"
                        VendorSub.SETTINGS -> return "$prefix Einstellungen lesen"
                    }
                }
                if (p.id == RaceID.PEQ_REALTIME) {
                    AirohaPEQ.parseRealtimePayload(d)?.let { b ->
                        return "$prefix Custom EQ: ${b.firstOrNull()?.shorts?.firstOrNull() ?: 0} Bänder, ${b.size} Raten"
                    }
                }
                if (p.id == RaceID.NVKEY_READ && d.size == 4) return "$prefix NVKEY 0x%04X lesen".format(d.u16(0))
                return prefix
            }
            fun f(l: Level) = "${l.percent} %${if (l.charging) " ⚡" else ""}"
            return when (val m = FlyccMessage.of(p)) {
                is FlyccMessage.BatteryMsg -> m.battery.let {
                    "$prefix Akku L ${f(it.left)}, R ${f(it.right)}, Case ${f(it.case)}, Deckel ${if (it.lidOpen) "offen" else "zu"}"
                }
                is FlyccMessage.Settings ->
                    "$prefix Einstellungen: ${m.settings.noiseControl?.logName ?: "?"}, EQ ${m.settings.eqPreset?.displayName ?: "?"}"
                is FlyccMessage.SetAck -> "$prefix Setzen 0x%02X: ${if (m.ok) "OK" else "abgelehnt"}".format(m.setting)
                is FlyccMessage.NoiseControlChanged -> "$prefix Noise Control am Bud → ${m.value.logName}"
                is FlyccMessage.GameModeChanged -> "$prefix Gaming-Modus ${if (m.on) "an" else "aus"}"
                is FlyccMessage.StatusEvent -> "$prefix Status-Event 0x%02X".format(m.event)
                is FlyccMessage.Info -> "$prefix Geräteinfo"
                is FlyccMessage.NvkeyValue -> "$prefix NVKEY-Wert (${m.value.size} Byte)"
                is FlyccMessage.PeqAck -> "$prefix Custom EQ: ${if (m.ok) "OK" else "abgelehnt"}"
                is FlyccMessage.Other -> prefix
            }
        }
    }
}
