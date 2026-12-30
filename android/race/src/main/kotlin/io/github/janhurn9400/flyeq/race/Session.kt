package io.github.janhurn9400.flyeq.race

import kotlinx.coroutines.CancellationException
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
    /** Set while BES2600 earbuds are connected: it does the talking, and nothing of RACE goes out. */
    val bes: BesControl? get() = null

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
    object NotConnected : BudsError("not connected")
    class Blocked(val reason: String) : BudsError("blocked: $reason")
    object Timeout : BudsError("no answer")
    object Rejected : BudsError("rejected")
    class VerificationFailed(val what: String) : BudsError(what)

    /** The buds report a chip the write commands were not verified on; the session stays read only. */
    class UnverifiedChip(val chip: String) : BudsError("chip $chip not verified")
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
    /**
     * The group `0x0901` last named on the old layout. The settings EQ byte is not enough there: with two slots saved
     * and the second one (group 6) playing, the Max V3 TB reports index 0 as if its first preset played (2026-12-26).
     */
    val playingGroup: Int? = null,
    /**
     * Connected, but the buds answered nothing since: usually another device (FlyEQ on a computer or tablet, or
     * Flycc) holds their control channel. Clears itself, and everything is read, as soon as anything arrives.
     */
    val isSilent: Boolean = false,
    /** Firmware build (`0x1E08`), read once per connection after the chip; null when the buds do not answer it. */
    val buildInfo: BuildInfo? = null,
    /** The audio stream as last read ([BudsSession.readAudioLink]); null while nothing plays or when not answered. */
    val audioLink: AudioLink? = null,
    /** Set by the app: the model the user picked has its live EQ confirmed (`CloneModel.liveEQ`). */
    val liveEQUnlocked: Boolean = false,
    /** Transparency level in 0.01 dB ([TransparencyGain]), null until read or on chips without it. */
    val transparencyGain: Int? = null,
    /** The last `0x2100/09` info answer (payload from `09`): byte 1 is Flycc's project id ([CloneModels.detect]). */
    val deviceInfo: ByteArray? = null,
    /** [battery] and [settings] were read on this connection. They stay over a short disconnect, so they can be older. */
    val batteryCurrent: Boolean = false,
    val settingsCurrent: Boolean = false,
    /** Set by the app for a profile looked at offline: how many factory presets its earbuds have. */
    val offlinePresetCount: Int? = null,
    /** The bass fix is being written: nothing else may be sent meanwhile ([BudsSession.setExclusive]). */
    val exclusive: Boolean = false,
    /** What a BES2600 pair's EQ is: its own, one of ours, or one from another app. Null on all other earbuds. */
    val besEQ: BesEQ.Opened? = null,
    /** BES2600: the EQ was read and backed up, so own ones can be built on it. */
    val besHasEQ: Boolean = false,
    /** The settings that can be changed on the connected BES2600 earbuds. */
    val besWritable: Set<Bes.Setting> = emptySet(),
    /** How much of the custom EQ sent last fits a BES2600 pair's limits (1 = all of it). */
    val customEQShare: Double = 1.0,
) {
    val isBES: Boolean get() = chip?.name == BesControl.CHIP_NAME
    val noiseControl: NoiseControl? get() = settings?.noiseControl
    /** Whether these earbuds have the transparency level (firmware traced: AB1571 and the Max V3 TB). */
    val supportsTransparencyGain: Boolean get() = TransparencyGain.isSupported(chip, deviceInfo)
    /** They forget the level (in the case), so the app has to keep it. */
    val forgetsTransparencyGain: Boolean get() = TransparencyGain.forgetsLevel(chip, deviceInfo)

    /** The factory preset playing; null while a custom slot plays. */
    val eqPreset: EQPreset?
        get() {
            if (isBES) return if (besEQ == BesEQ.Opened.ORIGINAL) EQPreset.SL_EQ else null
            val preset = settings?.eqPreset ?: return null
            if (eqSelection != settings.eqSelection) return null
            val n = eqPresetCount
            return if (chip?.isVerified == true || n == null || preset.raw < n) preset else null
        }

    /** Whether [BudsSession.setHeadsetColor] works on these headphones. */
    val canSetHeadsetColor: Boolean
        get() = isReady && writeAccess != WriteAccess.READ_ONLY && settingsCurrent && HeadsetColor.canChange(settings?.raw, deviceInfo)

    /**
     * The selected EQ group (1–5 factory presets, 6+ custom slots), from the settings answer; a saved slot on the old
     * layout that the settings answer cannot name comes from `0x0901` ([playingGroup]).
     */
    val eqSelection: Int?
        get() {
            // BES2600: the earbuds' own EQ counts as the one factory preset, one of ours as a custom slot.
            if (isBES) return when (besEQ) { BesEQ.Opened.ORIGINAL -> 1; BesEQ.Opened.CHANGED -> 6; else -> null }
            val announced = settings?.eqSelection
            val group = playingGroup
            return if (announced == 1 && group != null && hasOldLayoutSlotSaved && customSlots?.any { it.selection == group } == true) group
            else announced
        }

    /** A custom slot is saved on an old-layout chip, so index 0 in the settings answer may be wrong. */
    internal val hasOldLayoutSlotSaved: Boolean
        get() = isOldLayout && customSlots?.any { it.selection != null } == true

    private val isOldLayout: Boolean get() = chip?.isVerified != true && settings?.hasFullFlyccLayout != true

    /**
     * How many factory presets the buds have. The old layout counts saved custom slots in the settings EQ byte (the Max
     * V3 TB: 3, with one slot saved 4), so they are taken out once the slots were read.
     */
    val eqPresetCount: Int?
        get() {
            if (isBES) return if (allowsCustomEQ) 1 else 0
            val groups = settings?.eqPresetCount ?: return null
            val slots = customSlots
            if (!isOldLayout || slots == null) return groups
            val announced = settings.byte(DeviceSettings.EQ_PRESET_INDEX)!! shr 4
            return (announced - slots.count { it.selection != null }).coerceIn(0, EQPreset.entries.size)
        }

    val writeAccess: WriteAccess
        get() {
            val chip = chip ?: return WriteAccess.READ_ONLY
            if (isBES) return if (settings == null) WriteAccess.READ_ONLY else WriteAccess.EXPERIMENTAL
            if (chip.isVerified) return WriteAccess.VERIFIED
            return if (settings?.looksLikeFlycc == true) WriteAccess.EXPERIMENTAL else WriteAccess.READ_ONLY
        }

    /**
     * Custom EQ (`0x0E03`): verified chips, unverified ones with the full AB1571AM settings layout, or an
     * experimental chip whose picked model has its live EQ confirmed ([liveEQUnlocked], e.g. the Max V3 TB).
     */
    val allowsCustomEQ: Boolean
        get() = if (isBES) besHasEQ && besEQ != null
        else chip?.isVerified == true || (chip != null && settings?.hasFullFlyccLayout == true) ||
            (writeAccess == WriteAccess.EXPERIMENTAL && liveEQUnlocked)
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

    /**
     * The app's say on writes: false while the connected earbuds are not recognised yet, or another device profile
     * is shown, so no path (screen, widget, tile) sends one profile's settings to other earbuds. Reads go on.
     */
    var writesAllowed: () -> Boolean = { true }

    /** Messages the buds sent on their own (nothing was waiting for them), newest last. */
    /** Messages the buds sent on their own (no request waiting for them), with the raw frame, newest last. */
    val unsolicited = ArrayDeque<Unsolicited>()

    data class Unsolicited(val time: Long, val message: FlyccMessage, val bytes: ByteArray)

    private val stream = RaceStream()

    private class Waiter(val match: (FlyccMessage) -> Boolean, val result: CompletableDeferred<FlyccMessage>)

    private val waiters = mutableListOf<Waiter>()
    private var keepAlive: Job? = null
    private var refreshTask: Deferred<Unit>? = null
    private var batteryTask: Deferred<Unit>? = null
    private var chipTask: Deferred<Unit>? = null
    /** Any packet arrived since the link became ready. */
    private var heardOnThisLink = false
    /**
     * Counts connections. Work that outlives its connection compares it before it stores or reports anything: other
     * earbuds may be connected by then.
     */
    private var linkCount = 0
    private var lastChipName: String? = null
    /** BES2600 earbuds are connected: [BesControl] does the talking. */
    private var bes: BesControl? = null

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
            val bes = bes
            if (bes != null) {
                readSettings()
                bes.readEQ()
                if (this@BudsSession.bes === bes) updateBesEQ(bes, if (bes.hasEQ) bes.eq.holds else bes.opened)
                return@async
            }
            readBattery()
            readSettings()
            readBuildInfoOnce()
            Unit
        }
        refreshTask = task
        try { task.await() } finally { if (refreshTask === task) refreshTask = null }
    }

    /** Reads only the device info (battery levels and the case lid). Concurrent calls share one read. */
    suspend fun readBattery() {
        if (bes != null) { readSettings(); return } // one reply holds both
        batteryTask?.let { return it.await() }
        val task = scope.async {
            val info = request(FlyccCommand.requestInfo()) { it is FlyccMessage.Info } as FlyccMessage.Info
            FlyccMessage.batteryFromInfo(info.data)?.let { b -> _state.update { it.copy(battery = b, batteryCurrent = true) } }
            Unit
        }
        batteryTask = task
        try { task.await() } finally { if (batteryTask === task) batteryTask = null }
    }

    /** Called after each read of the settings: when something changed, and with every keep-alive. */
    var onSettings: (() -> Unit)? = null

    suspend fun readSettings(): DeviceSettings {
        bes?.let { bes ->
            val state = bes.readState() ?: throw BudsError.Timeout
            if (this.bes !== bes) throw BudsError.NotConnected
            heard()
            return showBesState(state)
        }
        val msg = request(FlyccCommand.requestSettings()) { it is FlyccMessage.Settings } as FlyccMessage.Settings
        _state.update { it.copy(settings = msg.settings, settingsCurrent = true) }
        if (msg.settings.eqSelection == 1 && _state.value.hasOldLayoutSlotSaved) {
            runCatching { readEQSelection() }.getOrNull()?.let { group -> _state.update { it.copy(playingGroup = group) } }
        }
        onSettings?.invoke()
        return msg.settings
    }

    private var buildInfoRead = false

    /** Reads the firmware build once per connection (read only; buds that do not answer it are asked once). */
    private suspend fun readBuildInfoOnce() {
        if (buildInfoRead || _state.value.chip == null) return
        buildInfoRead = true
        val msg = runCatching {
            request(FlyccCommand.requestBuildInfo(), 1_500) { it is FlyccMessage.Other && it.packet.id == RaceID.BUILD_INFO }
        }.getOrNull() as? FlyccMessage.Other
        msg?.let { m -> _state.update { it.copy(buildInfo = BuildInfo.parse(m.packet.payload)) } }
    }

    /**
     * Reads codec, bit rate and latency of the audio stream (read only). Null while nothing plays (the buds answer
     * with status 1 then) or when they do not support it.
     */
    suspend fun readAudioLink(): AudioLink? {
        if (!_state.value.isReady) return null
        val msg = runCatching {
            request(FlyccCommand.requestAudioLink(), 1_500) { it is FlyccMessage.Other && it.packet.id == RaceID.AUDIO_LINK }
        }.getOrNull() as? FlyccMessage.Other
        val link = msg?.let { AudioLink.parse(it.packet.payload) }
        _state.update { it.copy(audioLink = link) }
        return link
    }

    /** Reads the transparency level (`0x0901` module 7, read only). */
    suspend fun readTransparencyGain(): Int? {
        val s = _state.value
        if (!s.isReady || !s.supportsTransparencyGain) return null
        val msg = runCatching {
            request(TransparencyGain.readFrame(), 1_500) {
                it is FlyccMessage.Other && it.packet.id == RaceID.EQ_CURRENT && it.packet.type == RaceType.RESPONSE &&
                    it.packet.payload.size >= 2 && it.packet.payload.u8(0) == 7
            }
        }.getOrNull() as? FlyccMessage.Other
        val g = msg?.let { TransparencyGain.parseRead(it.packet.payload) } ?: return _state.value.transparencyGain
        _state.update { it.copy(transparencyGain = g) }
        return g
    }

    /** Sets the transparency level (RAM; the AB1571 stores it on power-off) and verifies it by reading it back. */
    suspend fun setTransparencyGain(centi: Int) {
        checkWritable()
        // The Max would change the noise cancelling level instead if the mode was just switched on the headphones.
        if (_state.value.forgetsTransparencyGain) readSettings()
        // Only in transparency: the buds apply the gain to the mode that plays (and store it for that mode on power-off).
        val s = _state.value
        if (!s.supportsTransparencyGain || !TransparencyGain.isAllowed(centi) || s.noiseControl != NoiseControl.TRANSPARENCY) {
            throw BudsError.Rejected
        }
        val msg = request(TransparencyGain.setFrame(centi), 3_000) {
            it is FlyccMessage.Other && it.packet.id == TransparencyGain.ANC_ID && it.packet.type == RaceType.RESPONSE
        } as? FlyccMessage.Other
        if (msg == null || TransparencyGain.parseSetAnswer(msg.packet.payload) != centi) throw BudsError.Rejected
        // The buds answer before the audio side has taken the value over, so an immediate read can still give the old
        // one: read back a few times (the CLI test read after 2 s).
        repeat(8) {
            delay(250)
            if (readTransparencyGain() == centi) return
        }
        throw BudsError.VerificationFailed("Transparency level not applied")
    }

    /** Reads the chip once per connection; concurrent callers share one read. */
    internal suspend fun ensureChip() {
        val s = _state.value
        if (s.chip != null || s.chipUnknown) return
        if (bes != null) {
            if (lastChipName != BesControl.CHIP_NAME) dropReadingsOfOtherEarbuds()
            lastChipName = BesControl.CHIP_NAME
            _state.update { it.copy(chip = ChipInfo(BesControl.CHIP_NAME)) }
            append(LogEntry.Direction.INFO, "Chip ${BesControl.CHIP_NAME}")
            return
        }
        chipTask?.let { return it.await() }
        val task = scope.async { readChip() }
        chipTask = task
        try { task.await() } finally { if (chipTask === task) chipTask = null }
    }

    /** Reads chip name and firmware (both read only). A failure leaves the session read only. */
    private suspend fun readChip() {
        val link = linkCount
        fun sameLink() = link == linkCount && _state.value.isReady
        try {
            val name = ChipInfo.text(readNVKey(ChipInfo.NAME_KEY)) ?: throw BudsError.Rejected
            val firmware = runCatching { ChipInfo.text(readNVKey(ChipInfo.FIRMWARE_KEY)) }.getOrNull()
            if (!sameLink()) throw BudsError.NotConnected
            val info = ChipInfo(name, firmware)
            if (name != lastChipName) dropReadingsOfOtherEarbuds()
            lastChipName = name
            _state.update { it.copy(chip = info, chipUnknown = false) }
            append(LogEntry.Direction.INFO, "Chip ${info.name}, Firmware ${info.firmware ?: "?"}" +
                if (info.isVerified) "" else " (not verified)")
        } catch (_: BudsError.Timeout) {
            // No answer (yet): leave it open, the next refresh or write asks again.
            append(LogEntry.Direction.INFO, "Chip not read yet (no answer)")
        } catch (e: BudsError.NotConnected) {
            throw e
        } catch (_: Exception) {
            if (!sameLink()) return
            dropReadingsOfOtherEarbuds()
            lastChipName = null
            _state.update { it.copy(chipUnknown = true) }
            append(LogEntry.Direction.INFO, "Chip not readable, read only")
        }
    }

    /**
     * Settings and battery stay over a short disconnect (the same earbuds come back). With other earbuds they must go:
     * the old settings would decide what may be sent to the new ones.
     */
    private fun dropReadingsOfOtherEarbuds() = _state.update {
        it.copy(settings = it.settings.takeIf { _ -> it.settingsCurrent }, battery = it.battery.takeIf { _ -> it.batteryCurrent })
    }

    /** Writes go to a verified chip, or experimentally to another chip whose settings have the Flycc layout. */
    internal suspend fun checkWritable(evenExclusive: Boolean = false) {
        if (_state.value.exclusive && !evenExclusive) throw BudsError.Blocked("the bass fix is being written")
        if (!writesAllowed()) throw BudsError.Blocked("earbuds not recognised yet")
        ensureChip()
        val s = _state.value
        if (s.chip == null && !s.chipUnknown) throw BudsError.Timeout // no answer; not a verdict on the chip
        val chip = s.chip ?: throw BudsError.UnverifiedChip("unknown")
        if (chip.isVerified) return
        if (s.settings == null || !s.settingsCurrent) runCatching { readSettings() }
        if (_state.value.let { !it.settingsCurrent || it.settings?.looksLikeFlycc != true }) throw BudsError.UnverifiedChip(chip.shortName)
    }

    /** Sets noise control and verifies it by reading the settings back. */
    suspend fun setNoiseControl(value: NoiseControl) {
        if (bes != null) {
            val raw = Bes.noiseModes.indexOf(value)
            if (raw < 0) throw BudsError.Rejected
            return setBes(Bes.Setting.NOISE, raw) { it.noise == value }
        }
        checkWritable()
        setAndVerify(FlyccCommand.set(value), SettingID.NOISE_CONTROL, value.logName) { it.noiseControl == value }
    }

    /**
     * Sets the EQ preset and verifies it by reading the settings back. Replaces an active custom EQ: if the buds
     * still report the same preset, it switches via a neighbour so the firmware reloads it.
     */
    suspend fun setEQPreset(value: EQPreset) {
        bes?.let { bes ->
            checkBesWritable()
            val result = bes.eq.restore(force = true)
            if (this.bes !== bes) throw BudsError.NotConnected
            updateBesEQ(bes)
            append(LogEntry.Direction.INFO, "BES EQ, original: $result")
            when (result) {
                BesEQ.Restored.RESTORED -> _state.update { it.copy(customEQ = null, customEQShare = 1.0) }
                BesEQ.Restored.UNREADABLE -> throw BudsError.Timeout
                else -> throw BudsError.VerificationFailed("EQ not applied")
            }
            return
        }
        checkWritable()
        val s = _state.value
        val all = EQPreset.entries.take(if (s.chip?.isVerified == true) 5 else s.eqPresetCount ?: 5)
        if (value !in all) throw BudsError.Rejected
        // From a saved slot on the old layout the group is switched like the slots are: with group 6 playing, the Max V3
        // TB answers the preset setting with OK and ignores it (2026-12-26).
        if (s.hasOldLayoutSlotSaved && s.customSlots?.any { it.selection != null && it.selection == s.eqSelection } == true) {
            return selectFactoryGroup(value.raw + 1)
        }
        if (s.customEQ != null && s.settings?.eqPreset == value) {
            val other = all[(all.indexOf(value) + 1) % all.size]
            setAndVerify(FlyccCommand.set(other), SettingID.EQ_PRESET, other.displayName) { it.eqPreset == other }
        }
        setAndVerify(FlyccCommand.set(value), SettingID.EQ_PRESET, value.displayName) { it.eqPreset == value }
        _state.update { it.copy(customEQ = null) }
    }

    /** Sets a further setting and verifies it by reading back. Refused unless approved in [OutgoingGuard]. */
    suspend fun setOption(option: BudsOption, value: Int) {
        if (bes != null) return when (option) {
            BudsOption.WEAR_DETECTION -> setBes(Bes.Setting.WEAR_DETECTION, value) { it.wearDetection == (value == 1) }
            BudsOption.GAME_MODE -> setBes(Bes.Setting.GAME_MODE, value) { it.gameMode == (value == 1) }
            else -> throw BudsError.Rejected
        }
        checkWritable()
        if (value !in option.values) throw BudsError.Rejected
        // Unverified chips: only settings their answer carries (the Max V3 TB's is shorter), and only from a value we
        // know, so the old one can always be written back.
        val s = _state.value
        if (s.chip?.isVerified != true && s.settings?.value(option)?.let { it in option.values } != true) throw BudsError.Rejected
        setAndVerify(FlyccCommand.set(option, value), option.raw, "${option.logName} → $value") { it.value(option) == value }
    }

    /**
     * Stores another colour in a Max V3 TB (setting 27) and reads it back. Only the pictures iPhone and Mac show depend
     * on it.
     */
    suspend fun setHeadsetColor(color: HeadsetColor) {
        checkWritable()
        val now = readSettings()
        if (!color.isUSBC || !HeadsetColor.canChange(now.raw, _state.value.deviceInfo)) throw BudsError.Rejected
        if (now.byte(HeadsetColor.SETTING) == color.ordinal) return
        setAndVerify(FlyccCommand.set(HeadsetColor.SETTING, color.ordinal), HeadsetColor.SETTING, "Headset color") {
            it.raw.size > HeadsetColor.SETTING && it.byte(HeadsetColor.SETTING) == color.ordinal
        }
    }

    /**
     * Switches one of the four writable "More from the Earbuds" features (see [ExtraSetting.writeValue])
     * and verifies it by reading the settings back, like [setOption]. Anything else is refused.
     */
    suspend fun setExtraFeature(setting: ExtraSetting, on: Boolean) {
        checkWritable()
        val now = _state.value.settings?.takeIf { _state.value.settingsCurrent } ?: readSettings()
        val raw = now.byte(setting.index) ?: throw BudsError.Rejected
        val value = setting.writeValue(raw, on) ?: throw BudsError.Rejected
        if (value == raw) return
        setAndVerify(FlyccCommand.set(setting.index, value), setting.index, "${setting.key} → $value") {
            it.byte(setting.index) == value
        }
    }

    /** The name the connected bud holds (`0xF203`), or null when it stores none or does not answer. */
    suspend fun readDeviceName(): String? {        if (bes != null) return null
        return runCatching { DeviceName.decode(readNVKey(DeviceName.MAIN_KEY), DeviceName.limit(DeviceName.MAIN_KEY)) }.getOrNull()
    }

    /**
     * Renames the earbuds the way Flycc does (approved + verified with the CLI 2026-12-17, docs/protocol.md):
     * the name goes to every key that already holds one, on both buds, and every copy is read back. A copy
     * that does not take the name gets its old value written back, like the CLI's `--restore`.
     * On Apple devices the system renames the buds itself (the firmware's AACP path); what is written here
     * is the name Android and Windows show.
     */
    suspend fun renameDevice(name: String) {
        checkWritable()
        val data = DeviceName.encode(name) ?: throw BudsError.Rejected
        val partner = partnerAddress()
        // Before: key -> (connected bud, partner bud); a key counts when a bud holds a name in it.
        // A key a bud does not answer counts as holding no name (the CLI wrote only keys with a name).
        val before = DeviceName.KEYS.associateWith { key ->
            runCatching { readNVKey(key) }.getOrDefault(ByteArray(0)) to
                partner?.let { runCatching { readNVKeyVia(key, it) }.getOrNull() }
        }
        val targets = DeviceName.KEYS.filter { key ->
            val (agent, other) = before.getValue(key)
            DeviceName.decode(agent) != null || other?.let { DeviceName.decode(it) } != null
        }
        if (targets.isEmpty()) throw BudsError.VerificationFailed("the earbuds store no name to change")
        try {
            for (key in targets) writeNVKey(key, data, partner)
            for (key in targets) {
                if (!readNVKey(key).contentEquals(data)) throw BudsError.VerificationFailed("device name not applied")
                if (partner != null && !readNVKeyVia(key, partner).contentEquals(data)) {
                    throw BudsError.VerificationFailed("device name not applied")
                }
            }
        } catch (e: Exception) {
            // Put back what each bud held, each write on its own, so one failure keeps no other from restoring.
            // writeNVKey writes the partner first, then the connected bud, so one call restores both.
            for (key in targets) {
                val (agent, other) = before.getValue(key)
                runCatching { writeNVKey(key, other ?: agent, partner) }
                if (other != null && !other.contentEquals(agent)) runCatching { writeNVKey(key, agent, null) }
            }
            throw e
        }
    }

    /** Sends a custom EQ curve (`0x0E03`, RAM only, replaces the preset curve) and waits for status 00. */
    suspend fun setCustomEQ(bands: List<PEQBand>, masterGain: Double = 0.0) {
        checkWritable()
        if (!_state.value.allowsCustomEQ) throw BudsError.UnverifiedChip(_state.value.chip?.shortName ?: "unknown")
        val frame = withContext(compute) { FlyccCommand.realtimePEQ(bands, masterGain) }
        val ack = request(frame) { it is FlyccMessage.PeqAck } as FlyccMessage.PeqAck
        if (!ack.ok) throw BudsError.Rejected
        _state.update { it.copy(customEQ = bands) }
    }

    // ---- BES2600

    /** The app's say on writes counts here too (earbuds not recognised yet, another profile shown). */
    private fun checkBesWritable() {
        if (!writesAllowed()) throw BudsError.Blocked("earbuds not recognised yet")
    }

    private fun updateBesEQ(bes: BesControl, holds: BesEQ.Opened = bes.eq.holds) =
        _state.update { it.copy(besEQ = holds, besHasEQ = bes.hasEQ) }

    private fun showBesState(state: Bes.State): DeviceSettings {
        val settings = DeviceSettings.of(state)
        _state.update { it.copy(settings = settings, settingsCurrent = true, battery = state.battery, batteryCurrent = true) }
        return settings
    }

    private suspend fun setBes(setting: Bes.Setting, value: Int, check: (Bes.State) -> Boolean) {
        val bes = bes ?: throw BudsError.NotConnected
        checkBesWritable()
        try {
            bes.set(setting, value, check)
        } finally {
            if (this.bes === bes) bes.state?.let(::showBesState)
        }
    }

    /**
     * Plays the earbuds' own EQ with [changes] on top; [flat]: [changes] alone, without their own EQ. The earbuds keep
     * it, also without the app. Replaces an EQ from another app, so only call it for the user's choice.
     */
    suspend fun setBesEQ(changes: List<PEQBand>, flat: Boolean = false) {
        val bes = bes ?: throw BudsError.NotConnected
        checkBesWritable()
        val own = bes.eq.backup?.let { Bes.parseEq(it.originalBytes) } ?: throw BudsError.NotConnected
        val undo = if (flat) own.peqBands.map { it.copy(gain = -it.gain) } else emptyList()
        val result = bes.eq.apply(changes + undo, force = true)
        if (this.bes !== bes) throw BudsError.NotConnected
        updateBesEQ(bes)
        append(LogEntry.Direction.INFO, "BES EQ: $result")
        when (result) {
            is BesEQ.Applied.Done -> _state.update {
                it.copy(customEQShare = result.share, customEQ = if (it.besEQ == BesEQ.Opened.ORIGINAL) null else changes)
            }
            BesEQ.Applied.Lost -> throw BudsError.Timeout
            BesEQ.Applied.NotTaken -> throw BudsError.VerificationFailed("EQ not applied")
            is BesEQ.Applied.Differs -> throw BudsError.VerificationFailed(
                if (result.restored) "The earbuds took other values, so their own EQ is back"
                else "The earbuds took other values. Choose “Original EQ”")
            BesEQ.Applied.Refused -> throw BudsError.Rejected
        }
    }

    /** The EQ a BES2600 pair holds now becomes its original one: what own EQs build on and what comes back. */
    fun adoptBesEQ(): Boolean {
        val bes = bes ?: return false
        if (!writesAllowed() || !bes.eq.adoptCurrent()) return false
        updateBesEQ(bes)
        _state.update { it.copy(customEQ = null) }
        return true
    }

    /** The BES2600 earbuds' own EQ as they reported it (backed up): their factory tuning, see [Bes.Eq.stockCurve]. */
    fun besOriginalEQ(): ByteArray? = bes?.eq?.backup?.originalBytes

    /** Reads a preset's factory tuning (NVKEY `0xE410 + preset`, `0x0A00`, read only). */
    suspend fun readStockCurve(preset: EQPreset): StockCurve =
        StockCurve.parse(readStockCurveData(preset)) ?: throw BudsError.Rejected

    /** The raw NVKEY value behind [readStockCurve] (the app caches it). */
    suspend fun readStockCurveData(preset: EQPreset): ByteArray {
        val s = _state.value
        val key = if (s.chip?.isVerified == true || s.settings?.hasFullFlyccLayout == true) {
            StockCurve.NVKEY_BASE + preset.raw
        } else {
            // Old layout (Max V3 TB): 0xF233 audio path → group list (0xF234) → 0xF260 + n, presets the buds announce.
            if (preset.raw >= (s.eqPresetCount ?: 0)) throw BudsError.Rejected
            val list = StockCurve.oldLayoutGroupList(readNVKey(StockCurve.OLD_AUDIO_PATH_KEY)) ?: throw BudsError.Rejected
            val keys = PEQSlots.parseGroupList(readNVKey(list))?.map { it.firstOrNull()?.key } ?: throw BudsError.Rejected
            keys.getOrNull(preset.raw) ?: throw BudsError.Rejected
        }
        return readNVKey(key)
    }

    /** Set by the app from the picked model (`CloneModel.liveEQ`); kept across reconnects. */
    fun setLiveEQUnlocked(on: Boolean) {
        _state.update { it.copy(liveEQUnlocked = on) }
    }

    /** Forgets the custom curve marker (after another app or the buds changed the EQ). */
    fun clearCustomEQ() {
        _state.update { it.copy(customEQ = null) }
    }

    // ---- Custom EQ slots (PeqSlots.kt). Every write goes to the partner bud first (relay 0x0D01), then to the
    // agent, and is read back from both. Approved + verified with the CLI 2026-12-05. Mirror of BudsSession+Slots.swift.

    /** Reads the four custom slots (group list + UI data, agent only). */
    suspend fun readSlots(): List<CustomSlot> {
        val list = readNVKey(PEQSlots.GROUP_LIST)
        if (PEQSlots.parseGroupList(list) == null) throw BudsError.Rejected
        val slots = (0 until PEQSlots.COUNT).map { i ->
            val selection = PEQSlots.selectionIndex(list, i)
            var content: CustomSlotContent = CustomSlotContent.Empty
            if (selection != null) {
                val bands = PEQSlots.decodeUI(readNVKey(PEQSlots.keys(i).ui))
                content = when {
                    bands == null || bands.isEmpty() -> CustomSlotContent.Unknown
                    bands.all { it.gain == 0.0 } -> CustomSlotContent.Flat
                    else -> CustomSlotContent.Bands(bands)
                }
            }
            CustomSlot(i, content, selection)
        }
        _state.update { it.copy(customSlots = slots) }
        return slots
    }

    /**
     * Saves bands to a slot like Flycc's "Save" (overwrites it), activates it and verifies on both buds.
     * With [select] false the previous selection is restored afterwards (used for resetting a slot).
     */
    suspend fun saveSlot(slot: Int, bands: List<PEQBand>, masterGain: Double = 0.0, select: Boolean = true) {
        checkWritable()
        checkSlotsWritable()
        if (slot !in 0 until PEQSlots.COUNT) throw BudsError.Rejected
        AirohaPEQ.validate(bands)
        val keys = PEQSlots.keys(slot)
        val coef = withContext(compute) { PEQSlots.coefficientData(bands, masterGain) }
        val data = mutableListOf(
            keys.ui to PEQSlots.uiData(bands),
            keys.extra to PEQSlots.extraData(slot, bands.size),
            keys.coef to coef,
        )
        val previous = readEQSelection()
        val partner = partnerAddress()
        val list = readNVKey(PEQSlots.GROUP_LIST)
        val newList = PEQSlots.groupList(list, slot) ?: throw BudsError.Rejected
        val index = PEQSlots.selectionIndex(newList, slot) ?: throw BudsError.Rejected
        if (!newList.contentEquals(list)) {
            if (partner != null && !readNVKeyVia(PEQSlots.GROUP_LIST, partner).contentEquals(list)) {
                throw BudsError.VerificationFailed("EQ list differs between the buds")
            }
            data += PEQSlots.GROUP_LIST to newList
        }
        for ((key, value) in data) writeNVKey(key, value, partner)
        for ((key, value) in data) {
            if (!readNVKey(key).contentEquals(value)) throw BudsError.VerificationFailed("NVKEY 0x%04X not applied".format(key))
            if (partner != null && !readNVKeyVia(key, partner).contentEquals(value)) {
                throw BudsError.VerificationFailed("NVKEY 0x%04X not applied on the second bud".format(key))
            }
        }
        applySlot(slot, partner)
        selectEQ(index)
        if (!select && previous != null && previous != index) selectEQ(previous)
        _state.update { it.copy(customEQ = null) }
        readSlots()
    }

    /** Writes the flat curve: the slot shows as free afterwards. */
    suspend fun resetSlot(slot: Int) = saveSlot(slot, PEQSlots.flatBands, select = false)

    /**
     * These slots are written only on verified chips: other layouts keep their curves under other keys (the Max V3 TB
     * uses `0xF27C + i`, see [saveOldLayoutSlot]), so FlyEQ's AB1571AM keys would land in the wrong place.
     */
    private fun checkSlotsWritable() {
        val chip = _state.value.chip
        if (chip?.isVerified != true) throw BudsError.UnverifiedChip(chip?.shortName ?: "unknown")
    }

    /** Activates a saved slot (`0x0900`, read back with `0x0901`). */
    suspend fun selectSlot(slot: Int) {
        checkWritable()
        checkSlotsWritable()
        val index = _state.value.customSlots?.firstOrNull { it.index == slot }?.selection ?: throw BudsError.Rejected
        selectEQ(index)
        _state.update { it.copy(customEQ = null) }
    }

    /**
     * Which `0x0900` group plays now (`0x0901`, read only). Used by the function test on the Max V3 TB to learn how its
     * groups are numbered before slots are ever written there. Mirror of RaceKit's `readEQGroup`.
     */
    suspend fun readEQGroup(): Int? = readEQSelection()

    /**
     * Switches to one of the factory groups the settings announce (`0x0900`, read back with `0x0901`). Only
     * 1…`eqPresetCount`, so nothing but an existing factory curve can be picked; custom slots stay with [selectSlot].
     * Approved by the maintainer 2026-12-15 for the function test on the Max V3 TB.
     */
    suspend fun selectFactoryGroup(index: Int) {
        checkWritable()
        val count = _state.value.eqPresetCount ?: 0
        if (index < 1 || index > count) throw BudsError.Rejected
        selectEQ(index)
        _state.update { it.copy(customEQ = null) }
    }

    /** What the save trial changed, so it can be undone. */
    data class OldLayoutTrial(val groupList: ByteArray, val coef: ByteArray, val previousGroup: Int?, val group: Int)

    /**
     * Function test on the Max V3 TB, first half: checks and backs up (reads only). Only when `0xF233` points to
     * `0xF234`, slot 1 is empty and not in the list yet. Keep the result to undo the trial even if saving fails.
     * Mirror of RaceKit's `prepareOldLayoutTrial`.
     */
    suspend fun prepareOldLayoutTrial(): OldLayoutTrial {
        checkWritable()
        val s = _state.value
        if (s.chip?.isVerified == true || s.settings?.hasFullFlyccLayout == true || !s.allowsCustomEQ) throw BudsError.Rejected
        if (StockCurve.oldLayoutGroupList(readNVKey(StockCurve.OLD_AUDIO_PATH_KEY)) != OldLayoutSlots.GROUP_LIST) {
            throw BudsError.VerificationFailed("EQ audio path is not 0xF234")
        }
        val list = readNVKey(OldLayoutSlots.GROUP_LIST)
        val added = OldLayoutSlots.groupList(list, 0)
            ?: throw BudsError.VerificationFailed("EQ group list unreadable or already holds slot 1")
        val coef = readNVKey(OldLayoutSlots.coefKey(0))
        if (!coef.contentEquals(OldLayoutSlots.EMPTY)) throw BudsError.VerificationFailed("Custom slot 1 is not empty")
        return OldLayoutTrial(list, coef, readEQSelection(), added.second)
    }

    /**
     * Second half (approved by the maintainer 2026-12-15): saves [bands] to custom slot 1 the way the Airoha SDK does on
     * the old layout: `0x0A03` + `0x0A01` coefficients to `0xF27C`, the group list `0xF234` with `0xF27C` appended,
     * `0x09FD 00 7C F2`, then `0x0900` to the new group. Every write is read back. Headphones: nothing is relayed.
     */
    suspend fun oldLayoutTrialSave(trial: OldLayoutTrial, bands: List<PEQBand>, masterGain: Double) {
        checkWritable()
        AirohaPEQ.validate(bands)
        val key = OldLayoutSlots.coefKey(0)
        val added = OldLayoutSlots.groupList(trial.groupList, 0)
        if (added == null || added.second != trial.group || !readNVKey(OldLayoutSlots.GROUP_LIST).contentEquals(trial.groupList) ||
            !readNVKey(key).contentEquals(trial.coef)) {
            throw BudsError.VerificationFailed("Earbuds changed since the backup")
        }
        val data = withContext(Dispatchers.Default) { OldLayoutSlots.coefficientData(bands, masterGain) }
        writeNVKey(key, data, null)
        if (!readNVKey(key).contentEquals(data)) throw BudsError.VerificationFailed("NVKEY 0xF27C not applied")
        writeNVKey(OldLayoutSlots.GROUP_LIST, added.first, null)
        if (!readNVKey(OldLayoutSlots.GROUP_LIST).contentEquals(added.first)) throw BudsError.VerificationFailed("NVKEY 0xF234 not applied")
        expect(response(RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_PREPARE, bytesOf(6, 0))), bytesOf(1))
        expect(response(RaceFrame.encode(RaceType.COMMAND, RaceID.PEQ_GROUP_APPLY, bytesOf(0) + le16(key))), bytesOf(0))
        selectEQ(added.second)
        _state.update { it.copy(customEQ = null) }
    }

    /**
     * Undoes the save trial: back to the group that played before, then the group list and slot 1 as they were, each
     * read back. Safe after a trial that stopped halfway. Does not ask [checkWritable]: with group 5 playing, the
     * settings EQ byte can point past the announced presets and the layout check would block the undo.
     */
    suspend fun undoOldLayoutTrial(trial: OldLayoutTrial) {
        ensureChip()
        if (_state.value.chip == null) throw BudsError.NotConnected
        val count = _state.value.settings?.eqPresetCount ?: 0
        selectEQ(trial.previousGroup?.takeIf { it in 1..count } ?: 1)
        val key = OldLayoutSlots.coefKey(0)
        if (!readNVKey(OldLayoutSlots.GROUP_LIST).contentEquals(trial.groupList)) {
            writeNVKey(OldLayoutSlots.GROUP_LIST, trial.groupList, null)
            if (!readNVKey(OldLayoutSlots.GROUP_LIST).contentEquals(trial.groupList)) throw BudsError.VerificationFailed("NVKEY 0xF234 not restored")
        }
        if (!readNVKey(key).contentEquals(trial.coef)) {
            writeNVKey(key, trial.coef, null)
            if (!readNVKey(key).contentEquals(trial.coef)) throw BudsError.VerificationFailed("NVKEY 0xF27C not restored")
        }
    }

    // ---- Old-layout slots (Max V3 TB, 0xF27C), the real "Save to earbuds", on both cups

    /**
     * Reads the four old-layout custom slots: the group list 0xF234 and which coefficient keys hold data. The old layout
     * stores no band data, so a used slot's curve cannot be read back: its content is Unknown (selectable) or Empty. The
     * app recognises its own EQs by the stored coefficients ([CustomSlot.coef]).
     */
    suspend fun readOldLayoutSlots(): List<CustomSlot> {
        // Only when A2DP really plays from 0xF234: the slot keys mean nothing with another group list.
        if (StockCurve.oldLayoutGroupList(readNVKey(StockCurve.OLD_AUDIO_PATH_KEY)) != OldLayoutSlots.GROUP_LIST) throw BudsError.Rejected
        val list = readNVKey(OldLayoutSlots.GROUP_LIST)
        if (PEQSlots.parseGroupList(list) == null) throw BudsError.Rejected
        val slots = (0 until OldLayoutSlots.COUNT).map { i ->
            val selection = OldLayoutSlots.selectionIndex(list, i)
            val coef = selection?.let { readNVKey(OldLayoutSlots.coefKey(i)).takeIf { it.size > 1 } }
            CustomSlot(i, if (coef == null) CustomSlotContent.Empty else CustomSlotContent.Unknown, selection, coef)
        }
        val group = runCatching { readEQSelection() }.getOrNull()
        _state.update { it.copy(customSlots = slots, playingGroup = group ?: it.playingGroup) }
        return slots
    }

    /**
     * Saves bands to an old-layout slot and activates it, on both cups (relay to the second one first, then the
     * connected one, each read back): like [saveSlot], but with the old-layout keys and no UI data.
     */
    suspend fun saveOldLayoutSlot(slot: Int, bands: List<PEQBand>, masterGain: Double = 0.0, select: Boolean = true) {
        checkWritable()
        checkOldLayoutSlotsWritable()
        if (slot !in 0 until OldLayoutSlots.COUNT) throw BudsError.Rejected
        AirohaPEQ.validate(bands)
        val key = OldLayoutSlots.coefKey(slot)
        val coef = withContext(compute) { OldLayoutSlots.coefficientData(bands, masterGain) }
        val previous = readEQSelection()
        val partner = secondCup()
        val list = readNVKey(OldLayoutSlots.GROUP_LIST)
        // Overwriting keeps the slot's place in the list; a fresh slot is appended.
        val existing = OldLayoutSlots.selectionIndex(list, slot)
        val (newList, index) = if (existing != null) list to existing else OldLayoutSlots.groupList(list, slot) ?: throw BudsError.Rejected
        val data = mutableListOf(key to coef)
        if (!newList.contentEquals(list)) {
            if (!readNVKeyVia(OldLayoutSlots.GROUP_LIST, partner).contentEquals(list)) {
                throw BudsError.VerificationFailed("EQ list differs between the cups")
            }
            data += OldLayoutSlots.GROUP_LIST to newList
        }
        writeOldLayout(data, partner)
        val apply = RaceFrame.encode(RaceType.COMMAND, RaceID.PEQ_GROUP_APPLY, bytesOf(0) + le16(key))
        expectPrepared(response(RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_PREPARE, bytesOf(6, 0))))
        expect(relay(apply, partner), bytesOf(0))
        expect(response(apply), bytesOf(0))
        selectEQ(index)
        if (!select && previous != null && previous != index) selectEQ(previous)
        _state.update { it.copy(customEQ = null) }
        readOldLayoutSlots()
    }

    /**
     * Frees an old-layout slot on both cups: writes the empty marker to its key and drops it from the group list. If it
     * was playing, the first preset plays; another slot that was playing keeps playing.
     */
    suspend fun resetOldLayoutSlot(slot: Int) {
        checkWritable()
        checkOldLayoutSlotsWritable()
        if (slot !in 0 until OldLayoutSlots.COUNT) throw BudsError.Rejected
        val list = readNVKey(OldLayoutSlots.GROUP_LIST)
        val index = OldLayoutSlots.selectionIndex(list, slot) ?: run { readOldLayoutSlots(); return } // already free
        val reduced = OldLayoutSlots.groupListRemoving(list, slot) ?: throw BudsError.Rejected
        val current = readEQSelection()
        writeOldLayout(listOf(OldLayoutSlots.coefKey(slot) to OldLayoutSlots.EMPTY, OldLayoutSlots.GROUP_LIST to reduced), secondCup())
        // Groups behind the removed one moved up by one: select the same curve again under its new number.
        if (current != null && current >= index) selectEQ(if (current == index) 1 else current - 1)
        _state.update { it.copy(customEQ = null) }
        runCatching { readSettings() } // the announced group count changed
        readOldLayoutSlots()
    }

    /** Writes the keys to both cups, then reads each back from both. */
    private suspend fun writeOldLayout(data: List<Pair<Int, ByteArray>>, partner: ByteArray) {
        for ((k, v) in data) writeNVKey(k, v, partner)
        for ((k, v) in data) {
            if (!readNVKey(k).contentEquals(v)) throw BudsError.VerificationFailed("NVKEY 0x%04X not applied".format(k))
            if (!readNVKeyVia(k, partner).contentEquals(v)) {
                throw BudsError.VerificationFailed("NVKEY 0x%04X not applied on the second cup".format(k))
            }
        }
    }

    /** Activates a saved old-layout slot (`0x0900`, read back with `0x0901`). */
    suspend fun selectOldLayoutSlot(slot: Int) {
        checkWritable()
        checkOldLayoutSlotsWritable()
        selectEQ(_state.value.customSlots?.firstOrNull { it.index == slot }?.selection ?: throw BudsError.Rejected)
        _state.update { it.copy(customEQ = null) }
    }

    /**
     * Writes are allowed on the old layout when the model's live EQ is unlocked (e.g. the Max V3 TB) and the chip is not
     * a verified or full-Flycc-layout one (those use the AB157x keys, [checkSlotsWritable]).
     */
    private fun checkOldLayoutSlotsWritable() {
        val s = _state.value
        if (!s.allowsCustomEQ || s.chip?.isVerified == true || s.settings?.hasFullFlyccLayout == true) {
            throw BudsError.UnverifiedChip(s.chip?.shortName ?: "unknown")
        }
    }

    // ---- The Max V3 TB bass fix on both cups (MusicLimiterFix.kt): read, back up, write, read back, undo on any
    // failure. Mirror of RaceKit's BudsSession+MusicLimiter.swift.

    /** While on, every other write is refused ([checkWritable]); reads go on. */
    fun setExclusive(on: Boolean) {
        _state.update { it.copy(exclusive = on) }
    }

    /**
     * Reads the music limiter's key from both cups (read only), for the state of the bass fix and its backup. An answer
     * that is missing or cut short is asked for again, up to [attempts] times in all; what was read stays. [onRetry]
     * runs before each new attempt.
     */
    suspend fun readMusicLimiterBothCups(attempts: Int = 1, onRetry: (Exception?) -> Unit = {}): MusicLimiterReading {
        val link = linkCount
        fun sameLink() = link == linkCount && _state.value.isReady
        var agent: ByteArray? = null
        var attempt = 1
        while (true) {
            val last = attempt >= attempts
            var failure: Exception? = null
            try {
                if (agent == null) {
                    agent = readNVKey(MusicLimiter.NVKEY, LIMITER_TIMEOUT_MILLIS).takeIf { last || it.size >= MusicLimiter.LENGTH }
                }
                agent?.let { a ->
                    val partner = oldLayoutPartner() ?: return MusicLimiterReading(a, null)
                    val value = readNVKeyVia(MusicLimiter.NVKEY, partner, LIMITER_TIMEOUT_MILLIS)
                    if (last || value.size >= MusicLimiter.LENGTH) return MusicLimiterReading(a, value)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (last) throw e
                failure = e
            }
            // After a new connection these may be other headphones: nothing read before may be mixed in.
            if (!sameLink()) throw failure ?: BudsError.NotConnected
            onRetry(failure)
            delay(1_000)
            if (!sameLink()) throw BudsError.NotConnected
            attempt += 1
        }
    }

    /**
     * Puts the bass fix ([fixed]) or the factory value on both cups. Each cup's target is made from its own data.
     * [backup] runs after reading and before the first write; if it throws, nothing is written. [recovery]: a known
     * factory value for cups whose data is unreadable after a write of ours broke off.
     */
    suspend fun setMusicLimiter(
        fixed: Boolean, recovery: ByteArray? = null, backup: (MusicLimiterReading) -> Unit,
        progress: (MusicLimiterStep) -> Unit = {},
    ): MusicLimiterReading {
        checkWritable(evenExclusive = true)
        val s = _state.value
        if (!s.allowsCustomEQ || s.chip?.isVerified == true || s.settings?.hasFullFlyccLayout == true ||
            !MusicLimiterFix.fits(s.chip?.name, s.chip?.firmware, s.deviceInfo)) {
            throw BudsError.UnverifiedChip(s.chip?.shortName ?: "unknown")
        }
        progress(MusicLimiterStep(MusicLimiterStep.Kind.READING))
        val partner = oldLayoutPartner() ?: throw MusicLimiterException(MusicLimiterException.Reason.CUP_MISSING)
        suspend fun read() = MusicLimiterReading(readNVKey(MusicLimiter.NVKEY, LIMITER_TIMEOUT_MILLIS),
            readNVKeyVia(MusicLimiter.NVKEY, partner, LIMITER_TIMEOUT_MILLIS))
        val before = read()
        val beforeOther = before.partner ?: ByteArray(0)
        fun target(value: ByteArray): ByteArray {
            val v = MusicLimiterFix.versions(value) ?: recovery?.let(MusicLimiterFix::versions)
                ?: throw MusicLimiterException(MusicLimiterException.Reason.UNKNOWN_DATA)
            return if (fixed) v.fixed else v.original
        }
        val other = target(beforeOther)
        val connected = target(before.agent)
        backup(before)
        progress(MusicLimiterStep(MusicLimiterStep.Kind.BACKED_UP))
        try {
            putLimiter(other, beforeOther, partner, progress)
            putLimiter(connected, before.agent, null, progress)
            // Once more both together: what counts is what the headphones hold now.
            val after = read()
            if (after != MusicLimiterReading(connected, other)) throw BudsError.VerificationFailed("Music limiter not applied")
            progress(MusicLimiterStep(MusicLimiterStep.Kind.FINISHED))
            return after
        } catch (_: Exception) {
            progress(MusicLimiterStep(MusicLimiterStep.Kind.UNDOING))
            if (!undoLimiter(before, partner)) throw MusicLimiterException(MusicLimiterException.Reason.UNFINISHED)
            progress(MusicLimiterStep(MusicLimiterStep.Kind.UNDONE))
            throw MusicLimiterException(MusicLimiterException.Reason.UNDONE)
        }
    }

    /** One cup ([partner] null: the connected one): write unless it holds the value already, then read back. */
    private suspend fun putLimiter(value: ByteArray, now: ByteArray, partner: ByteArray?, progress: (MusicLimiterStep) -> Unit) {
        val connected = partner == null
        if (value.contentEquals(now)) return progress(MusicLimiterStep(MusicLimiterStep.Kind.ALREADY_THERE, connected))
        progress(MusicLimiterStep(MusicLimiterStep.Kind.WRITING, connected))
        val prepare = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_PREPARE, le16(value.size))
        val write = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_WRITE, le16(MusicLimiter.NVKEY) + value)
        val back = if (partner != null) {
            expectPrepared(relay(prepare, partner, LIMITER_TIMEOUT_MILLIS))
            expect(relay(write, partner, LIMITER_TIMEOUT_MILLIS), bytesOf(0))
            readNVKeyVia(MusicLimiter.NVKEY, partner, LIMITER_TIMEOUT_MILLIS)
        } else {
            expectPrepared(response(prepare, LIMITER_TIMEOUT_MILLIS))
            expect(response(write, LIMITER_TIMEOUT_MILLIS), bytesOf(0))
            readNVKey(MusicLimiter.NVKEY, LIMITER_TIMEOUT_MILLIS)
        }
        if (!back.contentEquals(value)) throw BudsError.VerificationFailed("Music limiter not applied")
        progress(MusicLimiterStep(MusicLimiterStep.Kind.READ_BACK, connected))
    }

    /**
     * Puts back what the cups held, each on its own, so one that fails does not keep the other from it. True only when
     * both read back as before.
     */
    private suspend fun undoLimiter(before: MusicLimiterReading, partner: ByteArray): Boolean {
        var good = true
        for (address in listOf(partner, null)) {
            try {
                val now = if (address != null) readNVKeyVia(MusicLimiter.NVKEY, address, LIMITER_TIMEOUT_MILLIS)
                    else readNVKey(MusicLimiter.NVKEY, LIMITER_TIMEOUT_MILLIS)
                putLimiter(if (address == null) before.agent else before.partner ?: ByteArray(0), now, address) {}
            } catch (_: Exception) {
                good = false
            }
        }
        return good
    }

    /** The second cup's address for the relay on the old layout ([OldLayoutSlots.partner]); null when one cup answers. */
    private suspend fun oldLayoutPartner(): ByteArray? {
        val msg = request(RaceFrame.encode(RaceType.COMMAND, RaceID.TARGETS, ByteArray(0))) {
            it is FlyccMessage.Other && it.packet.id == RaceID.TARGETS && it.packet.type == RaceType.RESPONSE
        } as FlyccMessage.Other
        return OldLayoutSlots.partner(msg.packet.payload)
    }

    /**
     * Compares the two cups, part by part (read only, the reads the slots and the Bass Fix use anyway). [onFound] runs
     * after each part.
     */
    suspend fun compareSides(pauseMillis: Long = 2_000, onFound: (SidesReport) -> Unit = {}): SidesReport {
        val link = linkCount
        fun sameLink() = link == linkCount && _state.value.isReady
        if (!sameLink()) throw BudsError.NotConnected
        var report = SidesReport()
        fun found(part: SidesReport.Part, finding: SidesReport.Finding) {
            report = report.with(part, finding)
            onFound(report)
        }
        val partner = oldLayoutPartner() ?: run { found(SidesReport.Part.REACHABLE, SidesReport.Finding.UNREAD); return report }

        // An answer does not name its key: after a missing one a late answer is waited out before anything else is asked.
        suspend fun read(key: Int, far: Boolean): ByteArray? {
            for (attempt in 0..1) {
                if (!sameLink()) throw BudsError.NotConnected
                try {
                    return if (far) readNVKeyVia(key, partner, LIMITER_TIMEOUT_MILLIS) else readNVKey(key, 8_000)
                } catch (_: BudsError.Timeout) {
                    if (attempt == 0 || !far) delay(pauseMillis)
                }
            }
            return null
        }
        // Different counts only when a second look says the same.
        suspend fun compare(key: Int): Pair<SidesReport.Finding, ByteArray> {
            val nothing = SidesReport.Finding.UNREAD to ByteArray(0)
            for (attempt in 0..1) {
                val near = read(key, false) ?: return nothing
                val other = read(key, true) ?: return nothing
                if (near.contentEquals(other)) return (if (near.isEmpty()) SidesReport.Finding.UNREAD else SidesReport.Finding.SAME) to near
                // Cut short on the way, not a difference.
                if (near.isEmpty() || other.isEmpty()) { if (attempt == 0) continue else return nothing }
                if (attempt == 0) delay(pauseMillis)
            }
            return SidesReport.Finding.DIFFERENT to ByteArray(0)
        }

        val (list, groups) = compare(OldLayoutSlots.GROUP_LIST)
        found(SidesReport.Part.REACHABLE, if (list == SidesReport.Finding.UNREAD) list else SidesReport.Finding.SAME)
        if (list == SidesReport.Finding.UNREAD) return report
        found(SidesReport.Part.FIRMWARE, compare(ChipInfo.FIRMWARE_KEY).first)
        var equalizers = list
        for (entry in PEQSlots.parseGroupList(groups).orEmpty().flatten()) if (equalizers == SidesReport.Finding.SAME) equalizers = compare(entry.key).first
        found(SidesReport.Part.EQUALIZERS, equalizers)
        found(SidesReport.Part.BASS_FIX, compare(MusicLimiter.NVKEY).first)
        return report
    }

    /**
     * The second cup, for writes: headphones always have both, so a missing one is an error. Writing to one cup alone
     * would leave them playing different EQs.
     */
    private suspend fun secondCup(): ByteArray =
        oldLayoutPartner() ?: throw BudsError.VerificationFailed("The second ear cup did not answer")

    /**
     * Reads the music limiter (read only); null when the key has another layout. The 960 bytes are sometimes left
     * unanswered or cut short right after connecting, so they are asked for up to [attempts] times.
     */
    suspend fun readMusicLimiter(attempts: Int = 3): MusicLimiter? {
        repeat(attempts - 1) {
            try {
                MusicLimiter.parse(readNVKey(MusicLimiter.NVKEY, 5_000))?.let { limiter -> return limiter }
            } catch (_: BudsError.Timeout) {}
        }
        return MusicLimiter.parse(readNVKey(MusicLimiter.NVKEY, 5_000))
    }

    private suspend fun readEQSelection(): Int? {
        val d = response(RaceFrame.encode(RaceType.COMMAND, RaceID.EQ_CURRENT, bytesOf(0, 0)))
        return if (d.size >= 4) d.u8(3) else null
    }

    private suspend fun selectEQ(index: Int) {
        response(RaceFrame.encode(RaceType.COMMAND, RaceID.EQ_SELECT, bytesOf(0, 0, index)))
        val now = readEQSelection()
        _state.update { it.copy(playingGroup = now) }
        runCatching { readSettings() }
        if (now != index) throw BudsError.VerificationFailed("EQ selection not applied")
    }

    /** Partner bud address from `0x0D00` (null when only one bud is connected). */
    private suspend fun partnerAddress(): ByteArray? {
        val msg = request(RaceFrame.encode(RaceType.COMMAND, RaceID.TARGETS, ByteArray(0))) {
            it is FlyccMessage.Other && it.packet.id == RaceID.TARGETS && it.packet.type == RaceType.RESPONSE
        } as FlyccMessage.Other
        val p = msg.packet.payload
        return if (p.size >= 2) p.copyOfRange(0, 2) else null
    }

    private suspend fun writeNVKey(key: Int, data: ByteArray, partner: ByteArray?) {
        val prep = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_PREPARE, le16(data.size))
        val write = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_WRITE, le16(key) + data)
        if (partner != null) {
            expectPrepared(relay(prep, partner))
            expect(relay(write, partner), bytesOf(0))
        }
        expectPrepared(response(prep))
        expect(response(write), bytesOf(0))
    }

    private suspend fun applySlot(slot: Int, partner: ByteArray?) {
        val prep = RaceFrame.encode(RaceType.COMMAND, RaceID.NVKEY_PREPARE, bytesOf(6, 0))
        val apply = RaceFrame.encode(RaceType.COMMAND, RaceID.PEQ_GROUP_APPLY, bytesOf(0) + le16(PEQSlots.keys(slot).coef))
        expectPrepared(response(prep))
        if (partner != null) expect(relay(apply, partner), bytesOf(0))
        expect(response(apply), bytesOf(0))
    }

    private suspend fun readNVKeyVia(key: Int, partner: ByteArray, timeoutMillis: Long = 4_000): ByteArray = nvkeyLock.withLock {
        val d = relay(FlyccCommand.requestNVKey(key), partner, timeoutMillis)
        if (d.size < 2) throw BudsError.Rejected
        val n = d.u16(0)
        // One-byte values count too (the empty slot marker), as in the agent's `readNVKey`.
        if (d.size >= 2 + n) d.copyOfRange(2, 2 + n) else ByteArray(0)
    }

    private fun expect(got: ByteArray, wanted: ByteArray) {
        if (!got.contentEquals(wanted)) throw BudsError.Rejected
    }

    /**
     * Accepts an NVKEY-prepare ack. The Max's other cup answers "prepare" with 2, others with 1; both mean ready (the
     * write status and the read-back are the real guard).
     */
    private fun expectPrepared(got: ByteArray) {
        if (!got.contentEquals(bytesOf(1)) && !got.contentEquals(bytesOf(2))) throw BudsError.Rejected
    }

    /** Payload of the agent's response to one command. */
    private suspend fun response(frame: ByteArray, timeoutMillis: Long = 4_000): ByteArray {
        val id = frame.u16(4)
        val msg = request(frame, timeoutMillis) { it is FlyccMessage.Other && it.packet.id == id && it.packet.type == RaceType.RESPONSE }
        return (msg as FlyccMessage.Other).packet.payload
    }

    /** Payload of the partner's answer to a relayed command (indication `0x0D01`: address + inner response frame). */
    private suspend fun relay(inner: ByteArray, partner: ByteArray, timeoutMillis: Long = 4_000): ByteArray {
        val id = inner.u16(4)
        fun innerOf(m: FlyccMessage): RacePacket? {
            val p = (m as? FlyccMessage.Other)?.packet ?: return null
            if (p.id != RaceID.RELAY || p.type != RaceType.INDICATION || p.payload.size < 8) return null
            return RaceFrame.decodeOrNull(p.payload.copyOfRange(2, p.payload.size))
        }
        val msg = request(RaceFrame.encode(RaceType.COMMAND, RaceID.RELAY, partner + inner), timeoutMillis) { innerOf(it)?.id == id }
        return innerOf(msg)?.payload ?: throw BudsError.Rejected
    }

    // ---- Diagnostics (read only)

    /** Reads everything for a diagnostic report. Only read commands; unanswered reads are recorded as such. */
    suspend fun collectDiagnostics(platform: String? = null): Diagnostics {
        runCatching { ensureChip() }
        bes?.let { return besDiagnostics(it, platform) }
        val info = runCatching {
            (request(FlyccCommand.requestInfo()) { it is FlyccMessage.Info } as FlyccMessage.Info).data.hex()
        }.getOrNull()
        val settings = runCatching { readSettings().raw.hex() }.getOrNull()
        val short = minOf(requestTimeoutMillis, 1_500)
        val nvkeys = linkedMapOf<String, String>()
        for ((key, label) in Diagnostics.nvKeys) {
            nvkeys["0x%04X %s".format(key, label)] = try {
                readNVKey(key, short).let {
                    when {
                        it.isEmpty() -> "empty"
                        key in PRIVATE_NVKEYS -> "set, ${it.size} bytes (content hidden)"
                        else -> it.hex()
                    }
                }
            } catch (e: BudsError.NotConnected) {
                throw e
            } catch (_: Exception) {
                "no answer"
            }
        }
        val mmi = linkedMapOf<String, String>()
        for ((module, label) in Diagnostics.mmiModules) {
            mmi["Module $module $label"] = try {
                val msg = request(FlyccCommand.requestMMIConfig(module), short) {
                    it is FlyccMessage.Other && it.packet.id == RaceID.MMI_CONFIG_GET
                }
                (msg as FlyccMessage.Other).packet.payload.hex()
            } catch (e: BudsError.NotConnected) {
                throw e
            } catch (_: Exception) {
                "no answer"
            }
        }
        val queries = linkedMapOf<String, String>()
        for ((name, frame, id) in listOf(Triple("0x1E08 Build info", FlyccCommand.requestBuildInfo(), RaceID.BUILD_INFO),
                Triple("0x0CCF Audio link", FlyccCommand.requestAudioLink(), RaceID.AUDIO_LINK))) {
            queries[name] = try {
                (request(frame, short) { it is FlyccMessage.Other && it.packet.id == id } as FlyccMessage.Other).packet.payload.hex()
            } catch (e: BudsError.NotConnected) {
                throw e
            } catch (_: Exception) {
                "no answer"
            }
        }
        val s = _state.value
        val log = logLines()
        return Diagnostics(
            created = java.time.Instant.now(), chip = s.chip?.name, firmware = s.chip?.firmware,
            access = s.writeAccess.rawName, info = info, settings = settings, nvkeys = nvkeys, mmiConfig = mmi, queries = queries,
            log = log, platform = platform,
        )
    }

    private suspend fun besDiagnostics(bes: BesControl, platform: String?): Diagnostics {
        fun hex(b: ByteArray?) = b?.hex() ?: "none"
        val q = linkedMapOf(
            "BES EQ now" to hex(bes.eq.current), "BES EQ original" to hex(bes.eq.backup?.originalBytes),
            "BES EQ state" to (_state.value.besEQ?.name ?: "none"), "BES writes" to "${bes.eq.steps.size}")
        for (read in listOf(Bes.Read.SupportedFunctions, Bes.Read.Battery, Bes.Read.NoiseState)) q["BES ${read.label}"] = hex(bes.read(read))
        bes.eq.steps.lastOrNull()?.let {
            q["BES EQ last sent"] = hex(it.sent)
            q["BES EQ last answer"] = hex(it.answer)
            q["BES EQ last read back"] = hex(it.readBack)
        }
        q["Link"] = "BES2600 over GATT"
        val s = _state.value
        return Diagnostics(created = java.time.Instant.now(), chip = s.chip?.name, firmware = s.chip?.firmware,
            access = s.writeAccess.rawName, queries = q, log = logLines(), platform = platform)
    }

    private fun logLines() = _log.value.takeLast(200).map { e ->
        "${java.time.Instant.ofEpochMilli(e.time)} ${e.direction.name} ${e.text}" + if (e.bytes.isEmpty()) "" else " | " + e.bytes.hex()
    }

    // ---- Internals

    /** One NVKEY read (`0x0A00`), queued behind any other NVKEY read. */
    suspend fun readNVKey(key: Int, timeoutMillis: Long? = null): ByteArray = nvkeyLock.withLock {
        nvkeyQuietUntil?.let { until ->
            val wait = until - System.nanoTime() / 1_000_000
            if (wait > 0) delay(wait)
        }
        nvkeyQuietUntil = null
        maskNVKeyReply = key in PRIVATE_NVKEYS
        try {
            val msg = request(FlyccCommand.requestNVKey(key), timeoutMillis) { it is FlyccMessage.NvkeyValue }
            (msg as FlyccMessage.NvkeyValue).value
        } catch (e: BudsError.Timeout) {
            // A late answer lands as unsolicited during the pause instead of answering the next read.
            nvkeyQuietUntil = System.nanoTime() / 1_000_000 + NVKEY_LATE_GRACE_MILLIS
            throw e
        } finally {
            maskNVKeyReply = false
        }
    }

    /** Set while a private NVKEY is being read: its answer is logged without content. */
    private var maskNVKeyReply = false
    /** No NVKEY read before this (after a timeout, see [NVKEY_LATE_GRACE_MILLIS]). */
    private var nvkeyQuietUntil: Long? = null

    private suspend fun setAndVerify(frame: ByteArray, setting: Int, label: String, check: (DeviceSettings) -> Boolean) {
        val ack = request(frame) { it is FlyccMessage.SetAck && it.setting == setting } as FlyccMessage.SetAck
        if (!ack.ok) throw BudsError.Rejected
        val after = readSettings()
        if (!check(after)) throw BudsError.VerificationFailed("$label not applied")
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
        if (bes != null) throw BudsError.NotConnected // these earbuds speak no RACE
        val verdict = OutgoingGuard.check(frame)
        if (!verdict.allowed) throw BudsError.Blocked(verdict.reason)
        try {
            transport.write(frame)
        } catch (e: TransportException) {
            throw if (e.message?.startsWith("blocked") == true) BudsError.Blocked(e.message!!) else BudsError.NotConnected
        } catch (_: Exception) {
            throw BudsError.NotConnected
        }
        append(LogEntry.Direction.TX, RaceFrame.decodeOrNull(frame)?.let(::describe) ?: "?", frame)
    }

    private fun receive(chunk: ByteArray) {
        for (item in stream.feed(chunk)) {
            when (item) {
                is StreamItem.Packet -> {
                    heard()
                    val p = item.packet
                    val msg = FlyccMessage.of(p)
                    if (maskNVKeyReply && msg is FlyccMessage.NvkeyValue) {
                        // The user's own name: keep the header and length, not the text.
                        append(LogEntry.Direction.RX, "${describe(p)}, content hidden (${msg.value.size} bytes)",
                            p.bytes.copyOf(minOf(8, p.bytes.size)))
                    } else {
                        append(LogEntry.Direction.RX, describe(p), p.bytes)
                    }
                    apply(msg)
                    val w = waiters.firstOrNull { it.match(msg) }
                    if (w != null) {
                        waiters.remove(w)
                        w.result.complete(msg)
                    } else {
                        unsolicited.addLast(Unsolicited(System.currentTimeMillis(), msg, p.bytes))
                        while (unsolicited.size > 50) unsolicited.removeFirst()
                    }
                }
                is StreamItem.Junk -> append(LogEntry.Direction.RX, "No complete RACE frame", item.bytes)
                is StreamItem.Incomplete -> append(LogEntry.Direction.RX, "No complete RACE frame", item.bytes)
            }
        }
    }

    /** Something arrived from the earbuds; after a silent start everything is read now. */
    private fun heard() {
        heardOnThisLink = true
        if (!_state.value.isSilent) return
        _state.update { it.copy(isSilent = false) }
        append(LogEntry.Direction.INFO, "The earbuds answer again")
        val link = linkCount
        scope.launch {
            runCatching { refresh() }
            if (_state.value.isReady && link == linkCount) onConnected?.invoke()
        }
    }

    private fun apply(msg: FlyccMessage) {
        when (msg) {
            is FlyccMessage.BatteryMsg -> _state.update { it.copy(battery = msg.battery, batteryCurrent = true) }
            is FlyccMessage.Settings -> _state.update { it.copy(settings = msg.settings, settingsCurrent = true) }
            is FlyccMessage.Info -> _state.update { if (it.deviceInfo?.contentEquals(msg.data) == true) it else it.copy(deviceInfo = msg.data) }
            // Pushed when changed on the bud itself; re-read to keep the whole state consistent.
            is FlyccMessage.NoiseControlChanged -> scope.launch { runCatching { readSettings() } }
            // Lid opened or closed (or buds in/out of the case): the push carries no levels, so read them.
            is FlyccMessage.StatusEvent -> if (msg.event == CASE_EVENT) scope.launch { runCatching { readBattery() } }
            else -> {}
        }
    }

    /** Everything that belongs to one connection. */
    private fun resetLink(ready: Boolean) {
        // Custom curve unknown after a reconnect (RAM only), other buds may connect next.
        _state.update {
            it.copy(isReady = ready, isSilent = false, customEQ = null, customSlots = null, playingGroup = null, chip = null, chipUnknown = false,
                deviceInfo = null, buildInfo = null, audioLink = null, transparencyGain = null,
                batteryCurrent = false, settingsCurrent = false,
                besEQ = null, besHasEQ = false, besWritable = bes?.writable.orEmpty(), customEQShare = 1.0)
        }
        buildInfoRead = false
        heardOnThisLink = false
        chipTask = null
        refreshTask = null
        batteryTask = null
    }

    private fun linkReady() {
        linkCount += 1
        val link = linkCount
        bes = transport.bes
        bes?.onChange = { scope.launch { runCatching { readSettings() } } }
        bes?.onLog = { dir, text, bytes -> append(dir, text, bytes) }
        resetLink(ready = true)
        stream.reset()
        append(LogEntry.Direction.INFO, "Connected")
        scope.launch {
            // Right after connecting the buds sometimes miss the first request; try the initial read a few times.
            for (attempt in 0 until 3) {
                if (link != linkCount) return@launch // connected anew meanwhile: that connection does it
                try {
                    refresh()
                    break
                } catch (_: Exception) {
                    // Two tries and not a single packet: say so now (the keep-alive keeps asking, `receive`
                    // takes it from there) instead of after the third.
                    if (attempt >= 2 || !_state.value.isReady || (attempt > 0 && !heardOnThisLink)) break
                    delay(600)
                }
            }
            if (!_state.value.isReady || link != linkCount) return@launch
            if (!heardOnThisLink) {
                _state.update { it.copy(isSilent = true) }
                append(LogEntry.Direction.INFO, "The earbuds do not answer")
                return@launch
            }
            onConnected?.invoke()
        }
        keepAlive?.cancel()
        val interval = keepAliveMillis
        if (interval <= 0) return
        keepAlive = scope.launch {
            while (isActive) {
                // Ask more often while the buds stay silent, so they come back quickly once they are free.
                delay(if (_state.value.isSilent) minOf(interval, 5_000) else interval)
                if (!_state.value.isReady) return@launch
                runCatching { readSettings() }
            }
        }
    }

    private fun linkLost() {
        bes = null
        resetLink(ready = false)
        keepAlive?.cancel()
        append(LogEntry.Direction.INFO, "Disconnected")
        for (w in waiters.toList()) w.result.completeExceptionally(BudsError.NotConnected)
        waiters.clear()
    }

    private fun append(dir: LogEntry.Direction, text: String, bytes: ByteArray = ByteArray(0)) {
        _log.update { (it + LogEntry(System.currentTimeMillis(), dir, text, bytes)).takeLast(logLimit) }
    }

    companion object {
        /** 960 bytes through the relay take longer than the usual answers (AirReps Studio's 1.8 s were too short). */
        private const val LIMITER_TIMEOUT_MILLIS = 25_000L

        /** Status event `0D 06`: case lid / case state changed (sonabud). */
        const val CASE_EVENT = 0x06

        /**
         * NVKEYs that may hold what the user typed (the earbuds' name): the session log and the diagnostics report
         * show only their length, since reports often end up in public GitHub issues. Mirror of RaceKit.
         */
        val PRIVATE_NVKEYS = setOf(0xF203)

        /**
         * After an NVKEY read timed out, the next one waits this long: the answer names no key, so a late answer to
         * the first would otherwise be taken for the second (AirReps Studio hit the same with late flash page replies).
         */
        const val NVKEY_LATE_GRACE_MILLIS = 1_000L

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
                        VendorSub.INFO -> return "$prefix Request device info"
                        VendorSub.SETTINGS -> return "$prefix Read settings"
                    }
                }
                if (p.id == RaceID.PEQ_REALTIME) {
                    AirohaPEQ.parseRealtimePayload(d)?.let { b ->
                        return "$prefix Custom EQ: ${b.firstOrNull()?.shorts?.firstOrNull() ?: 0} band(s), ${b.size} rates"
                    }
                }
                if (p.id == RaceID.NVKEY_READ && d.size == 4) return "$prefix Read NVKEY 0x%04X".format(d.u16(0))
                when (p.id) {
                    RaceID.NVKEY_PREPARE -> if (d.size == 2) return "$prefix Prepare NVKEY write (${d.u16(0)} bytes)"
                    RaceID.NVKEY_WRITE -> if (d.size >= 2) return "$prefix Write NVKEY 0x%04X (${if (d.u16(0) == MusicLimiter.NVKEY) "music limiter" else "EQ slot"})".format(d.u16(0))
                    RaceID.PEQ_GROUP_APPLY -> if (d.size == 3) return "$prefix Apply EQ slot (0x%04X)".format(d.u16(1))
                    RaceID.EQ_SELECT -> if (d.size == 3) return "$prefix Select EQ group ${d.u8(2)}"
                    RaceID.EQ_CURRENT -> return "$prefix Read selected EQ group"
                    RaceID.TARGETS -> return "$prefix Request buds"
                    RaceID.RELAY -> if (d.size >= 8) {
                        RaceFrame.decodeOrNull(d.copyOfRange(2, d.size))?.let { return "$prefix to second bud: ${describe(it)}" }
                    }
                }
                return prefix
            }
            fun f(l: Level) = "${l.percent} %${if (l.charging) " ⚡" else ""}"
            return when (val m = FlyccMessage.of(p)) {
                is FlyccMessage.BatteryMsg -> m.battery.let {
                    "$prefix Battery L ${f(it.left)}, R ${f(it.right)}, Case ${f(it.case)}, lid ${if (it.lidOpen) "open" else "closed"}"
                }
                is FlyccMessage.Settings ->
                    "$prefix Settings: ${m.settings.noiseControl?.logName ?: "?"}, EQ ${m.settings.eqPreset?.displayName
                        ?: m.settings.eqSelection?.let { if (it > EQPreset.entries.size) "group $it (custom slot)" else null } ?: "?"}"
                is FlyccMessage.SetAck -> "$prefix Set 0x%02X: ${if (m.ok) "OK" else "rejected"}".format(m.setting)
                is FlyccMessage.NoiseControlChanged -> "$prefix Noise Control on the bud → ${m.value.logName}"
                is FlyccMessage.GameModeChanged -> "$prefix Gaming mode ${if (m.on) "on" else "off"}"
                is FlyccMessage.StatusEvent -> "$prefix Status-Event 0x%02X".format(m.event)
                is FlyccMessage.Info -> "$prefix Device info"
                is FlyccMessage.NvkeyValue -> "$prefix NVKEY value (${m.value.size} bytes)"
                is FlyccMessage.PeqAck -> "$prefix Custom EQ: ${if (m.ok) "OK" else "rejected"}"
                is FlyccMessage.Other -> prefix
            }
        }
    }
}
