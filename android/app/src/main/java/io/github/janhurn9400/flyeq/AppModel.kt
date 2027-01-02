package io.github.janhurn9400.flyeq

import io.github.janhurn9400.flyeq.popup.BatteryPopups
import io.github.janhurn9400.flyeq.popup.PopupEQ
import io.github.janhurn9400.flyeq.ui.miniFreqs
import io.github.janhurn9400.flyeq.race.ChipInfo
import io.github.janhurn9400.flyeq.race.ExtraSetting
import io.github.janhurn9400.flyeq.race.CloneModel
import android.media.AudioPlaybackConfiguration
import android.media.AudioManager
import android.media.AudioAttributes
import android.app.Application
import io.github.janhurn9400.flyeq.bt.DemoHuilian
import io.github.janhurn9400.flyeq.race.HR
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.DeviceProfile
import io.github.janhurn9400.flyeq.race.ProfileMatch
import io.github.janhurn9400.flyeq.bt.BudsLink
import io.github.janhurn9400.flyeq.bt.SppLink
import io.github.janhurn9400.flyeq.race.Bes
import io.github.janhurn9400.flyeq.race.BesControl
import io.github.janhurn9400.flyeq.race.BesEQ
import io.github.janhurn9400.flyeq.race.BudsError
import io.github.janhurn9400.flyeq.race.BudsOption
import io.github.janhurn9400.flyeq.race.BudsSession
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.FoundSound
import io.github.janhurn9400.flyeq.race.PreferenceSearch
import io.github.janhurn9400.flyeq.race.EQMode
import io.github.janhurn9400.flyeq.race.EQChange
import io.github.janhurn9400.flyeq.race.BassRoom
import io.github.janhurn9400.flyeq.race.MusicHeadroom
import io.github.janhurn9400.flyeq.race.MusicLimiter
import io.github.janhurn9400.flyeq.race.MusicLimiterReading
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.CustomSlot
import io.github.janhurn9400.flyeq.race.CustomSlotContent
import io.github.janhurn9400.flyeq.race.OldLayoutSlots
import io.github.janhurn9400.flyeq.race.PEQSlots
import io.github.janhurn9400.flyeq.race.DemoBuds
import io.github.janhurn9400.flyeq.race.PEQBand
import io.github.janhurn9400.flyeq.race.PEQFit
import io.github.janhurn9400.flyeq.race.DemoStock
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.StockCurve
import io.github.janhurn9400.flyeq.race.SoundAxes
import io.github.janhurn9400.flyeq.race.ToneEQ
import io.github.janhurn9400.flyeq.race.TransparencyGain
import io.github.janhurn9400.flyeq.race.hex
import io.github.janhurn9400.flyeq.race.hexBytes
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.OutgoingGuard
import io.github.janhurn9400.flyeq.race.PEQError
import io.github.janhurn9400.flyeq.race.WriteAccess
import io.github.janhurn9400.flyeq.race.PresetError
import io.github.janhurn9400.flyeq.race.PresetLibrary
import io.github.janhurn9400.flyeq.race.SoundMatch
import io.github.janhurn9400.flyeq.race.SharedPreset
import io.github.janhurn9400.flyeq.race.SidesReport
import io.github.janhurn9400.flyeq.race.EQTextImport
import io.github.janhurn9400.flyeq.race.from
import io.github.janhurn9400.flyeq.race.shared
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the screens show about the link, derived from the RFCOMM state and the session. */
sealed interface Connection {
    data object Starting : Connection
    data object NoPermission : Connection
    data object BluetoothOff : Connection
    data object Unsupported : Connection
    data object Searching : Connection
    data class Connecting(val name: String) : Connection
    data class Ready(val name: String) : Connection
    data class Reconnecting(val name: String) : Connection
}

/**
 * Owns the Bluetooth link and the session; UI, widget and tile actions go through here. One per process
 * ([FlyEQApp.model]), so the widget and the Quick Settings tile share it with the screens.
 * Mirror of FlyEQ/Sources/AppModel.swift.
 */
class AppModel(private val app: Application) {
    private val viewModelScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    @Suppress("UNCHECKED_CAST")
    private fun <T : Application> getApplication(): T = app as T
    val isDemo: Boolean = DemoMode.enabled
    /** EQs made by [newCustom] that the user has not touched yet, and what played before each was made. */
    private val draftEQs = mutableSetOf<String>()
    private val playedBeforeDraft = mutableMapOf<String, Choice>()
    private val link: BudsLink? = if (isDemo) null else BudsLink(app, viewModelScope, ::besBackup, ::saveBesBackup)
    private val demo: DemoBuds? = if (isDemo) DemoBuds(viewModelScope, nvkeys = DemoStock.nvkeys).apply {
        seedForeignSlot()
        // HR demo: another Airoha chip whose settings answer is not Flycc's layout, so the app shows "read only".
        if (DemoMode.hr) { chipName = "AB1562AE_HR"; settings = byteArrayOf(0x0A, 0x00) }
        // Connected, but nothing answers (as when another device holds the buds).
        if (DemoMode.silent) silent = true
        if (DemoMode.max) DemoMax.apply(this, app)
    } else null
    val session = BudsSession(link ?: if (DemoMode.bes) DemoBes(viewModelScope) else demo!!, viewModelScope)
    /** BES2600 earbuds are connected, but the search for their control channel still needs its permission. */
    val needsScanPermission: StateFlow<Boolean> = link?.besLink?.needsScanPermission ?: MutableStateFlow(false)

    /**
     * The state of the earbuds shown. While another profile is looked at, or new earbuds wait for "Add", it reads as not
     * connected and holds none of the connected ones' values: nothing of theirs is shown, stored or sent for this profile.
     */
    val buds: StateFlow<BudsState> = ShownBuds()
    /** The connected earbuds themselves, whoever they belong to (setup, hints, report). */
    val connectedBuds: StateFlow<BudsState> = session.state
    val log = session.log

    // ---- Device profiles (one per pair of earbuds; mirror of AppModel+Profiles on iOS and the Mac)
    //
    // Each pair keeps its own EQs, Personal Tuning, factory tunings, model choice and battery log. Known earbuds open
    // their profile when they connect; new ones are offered ("Add"). Another profile can be viewed and edited
    // offline; nothing is written to the connected earbuds then (`session.writesAllowed`). On Android the earbuds are
    // told apart by their Bluetooth address, so two identical pairs keep two profiles.

    private val profileStore = ProfileStore(app, isDemo)
    private val _profiles = MutableStateFlow(profileStore.migrateIfNeeded(app.getString(R.string.profile_my_earbuds)))
    val profiles: StateFlow<List<DeviceProfile>> = _profiles.asStateFlow()
    private val _currentProfileID = MutableStateFlow(
        profileStore.currentID?.takeIf { id -> _profiles.value.any { it.id == id } } ?: _profiles.value.firstOrNull()?.id
    )
    /** The profile shown: the connected earbuds' one, or any other one to look at and edit offline. */
    val currentProfileID: StateFlow<String?> = _currentProfileID.asStateFlow()
    private val _connectedProfileID = MutableStateFlow<String?>(null)
    /** The profile of the earbuds connected now; null while none are connected or new ones wait for "Add". */
    val connectedProfileID: StateFlow<String?> = _connectedProfileID.asStateFlow()

    /** Earbuds connected that no profile knows yet, waiting for "Add" (or "Are these your …?"). */
    data class NewEarbuds(
        val linkID: String, val bluetoothName: String, val chip: String?, val chipShort: String?,
        val model: CloneModel?, val suggestion: String?,
    )
    private val _newEarbuds = MutableStateFlow<NewEarbuds?>(null)
    val newEarbuds: StateFlow<NewEarbuds?> = _newEarbuds.asStateFlow()
    /** Known earbuds connected while something runs for the profile shown: offered instead of switching at once. */
    private val _switchOffer = MutableStateFlow<String?>(null)
    val switchOffer: StateFlow<String?> = _switchOffer.asStateFlow()
    /** The connected earbuds are recognised and their profile is the one shown: only then is anything written. */
    private val _showsConnected = MutableStateFlow(false)
    val showsConnected: StateFlow<Boolean> = _showsConnected.asStateFlow()

    private fun updateShown() {
        _showsConnected.value = _connectedProfileID.value != null && _connectedProfileID.value == _currentProfileID.value
    }

    /** The profile whose earbuds the session's last readings (battery, settings) came from. */
    private var readingsProfile: String? = null

    private fun shown(s: BudsState): BudsState {
        val current = _currentProfileID.value
        val connected = _connectedProfileID.value
        // Readings from before this connection stay visible for the same earbuds, never for others.
        val own = current != null && readingsProfile == current
        if (connected != null && connected == current) {
            return if (own || (s.batteryCurrent && s.settingsCurrent)) s
            else s.copy(battery = s.battery.takeIf { s.batteryCurrent }, settings = s.settings.takeIf { s.settingsCurrent })
        }
        val keeps = own && connected == null && _newEarbuds.value == null
        return s.copy(
            isReady = false, battery = s.battery.takeIf { keeps }, settings = s.settings.takeIf { keeps }, chip = null,
            chipUnknown = false, customEQ = null, customSlots = null, buildInfo = null, audioLink = null,
            transparencyGain = null, deviceInfo = null, offlinePresetCount = currentProfile()?.presetCount,
        )
    }

    /** [shown] as a flow; its value is always up to date, also right after a command. */
    @OptIn(kotlinx.coroutines.ExperimentalForInheritanceCoroutinesApi::class)
    private inner class ShownBuds : StateFlow<BudsState> {
        override val value: BudsState get() = shown(session.state.value)
        override val replayCache: List<BudsState> get() = listOf(value)
        override suspend fun collect(collector: kotlinx.coroutines.flow.FlowCollector<BudsState>): Nothing {
            combine(session.state, _currentProfileID, _connectedProfileID, _newEarbuds) { _, _, _, _ -> value }
                .distinctUntilChanged().collect(collector)
            kotlinx.coroutines.awaitCancellation()
        }
    }

    fun currentProfile(): DeviceProfile? = _profiles.value.firstOrNull { it.id == _currentProfileID.value }
    fun connectedProfile(): DeviceProfile? = _profiles.value.firstOrNull { it.id == _connectedProfileID.value }
    /** EQs belong to a pair of earbuds: none can be made or imported before the first earbuds were added. */
    fun hasProfile(): Boolean = _currentProfileID.value != null

    val connection: StateFlow<Connection> =
        (link?.state ?: MutableStateFlow(SppLink.State.Ready(DemoMode.name))).combine(session.state) { l, s ->
            when (l) {
                SppLink.State.Idle -> Connection.Starting
                SppLink.State.NoPermission -> Connection.NoPermission
                SppLink.State.BluetoothOff -> Connection.BluetoothOff
                SppLink.State.Unsupported -> Connection.Unsupported
                SppLink.State.Searching -> Connection.Searching
                is SppLink.State.Connecting -> Connection.Connecting(l.name)
                is SppLink.State.Ready -> if (s.isReady) Connection.Ready(l.name) else Connection.Connecting(l.name)
                is SppLink.State.Disconnected -> Connection.Reconnecting(l.name)
            }
        }.stateIn(viewModelScope, SharingStarted.Eagerly, Connection.Starting)

    private val _pendingNoise = MutableStateFlow<NoiseControl?>(null)
    val pendingNoise: StateFlow<NoiseControl?> = _pendingNoise.asStateFlow()
    /** A setting being written, with the value the controls already show (the buds confirm by reading back). */
    data class OptionWrite(val option: BudsOption, val value: Int)
    private val _pendingOption = MutableStateFlow<OptionWrite?>(null)
    val pendingOption: StateFlow<OptionWrite?> = _pendingOption.asStateFlow()
    /** Picked while another setting was being written; sent right after it. */
    private var queuedOption: OptionWrite? = null
    /** Transparency level (0.01 dB) being written. */
    private val _pendingTransparency = MutableStateFlow<Int?>(null)
    val pendingTransparency: StateFlow<Int?> = _pendingTransparency.asStateFlow()
    /** The setting the buds just confirmed: a check shows briefly next to its title. */
    private val _savedOption = MutableStateFlow<BudsOption?>(null)
    val savedOption: StateFlow<BudsOption?> = _savedOption.asStateFlow()
    private var savedJob: Job? = null
    private var extraFeatureJob: Job? = null

    /** The value a setting's controls show: the one being written, else what the buds report. */
    fun shownValue(option: BudsOption, s: BudsState, pending: OptionWrite?): Int? =
        queuedOption?.takeIf { it.option == option }?.value
            ?: pending?.takeIf { it.option == option }?.value
            ?: s.settings?.value(option)

    private val _pendingEQ = MutableStateFlow<EQPreset?>(null)
    val pendingEQ: StateFlow<EQPreset?> = _pendingEQ.asStateFlow()

    /** Factory tuning per preset (NVKEY `0xE410 + n`, read only), cached for one pair of buds and firmware. */
    private var prefs = profileStore.stockPrefs(_currentProfileID.value)
    private val _stockCurves = MutableStateFlow(loadStock())
    val stockCurves: StateFlow<Map<EQPreset, StockCurve>> = _stockCurves.asStateFlow()

    /** One message at a time, shown as a snackbar. */
    private val _error = MutableStateFlow<String?>(null)
    val error: StateFlow<String?> = _error.asStateFlow()

    /**
     * Audio started playing (any app). The buds refuse a live curve while nothing plays and load their stored EQ
     * when the stream starts, so whatever should play live (own EQ, compensated preset, outdated slot) is sent again,
     * a moment after the start (a preset switch right at the stream start hung the firmware; this waits it out).
     */
    private var resendJob: Job? = null

    private fun audioStarted() {
        resendJob?.cancel()
        resendJob = viewModelScope.launch {
            delay(1500)
            if (buds.value.isBES) return@launch // they keep their EQ
            // Another device may have chosen an EQ since: read what the buds play before sending ours over it.
            if (activeCustomID.value != null) runCatching { session.readSettings() }
            resendLiveCurve()
        }
    }

    /** Sends the live curve that should play now again; nothing when a preset or a current slot plays as stored. */
    private fun resendLiveCurve() {
        val s = buds.value
        if (onlyReads || !canWrite(s) || s.isBES || _pendingEQ.value != null || _pendingSlot.value != null) return
        if (hearingSuspended) { hearingTestPreset?.let(::playForHearingTest); return }
        val active = if (keepActiveCustom()) activeCustomID.value?.let(::customEQ) else null
        val slot = activeSlot(s)
        val preview = preview
        when {
            preview != null -> send(preview)
            active != null -> send(active)
            slot != null -> slotOwner(slot)?.let { if (budsState(it, s) != BudsSlotState.Saved(slot.index)) applyCustom(it.id) }
            else -> s.eqPreset?.let(::sendCompensatedPreset)
        }
    }

    private val playbackCallback = object : AudioManager.AudioPlaybackCallback() {
        private var playing = false
        override fun onPlaybackConfigChanged(configs: MutableList<AudioPlaybackConfiguration>) {
            val now = configs.any { it.audioAttributes.usage == AudioAttributes.USAGE_MEDIA || it.audioAttributes.usage == AudioAttributes.USAGE_GAME }
            if (now && !playing) audioStarted()
            playing = now
        }
    }

    init {
        app.getSystemService(AudioManager::class.java)
            ?.registerAudioPlaybackCallback(playbackCallback, android.os.Handler(android.os.Looper.getMainLooper()))
    }

    init {
        // Once per connection, after the chip is known: read the factory curves the app does not have yet.
        viewModelScope.launch {
            // Keyed on the live EQ too: picking a model that unlocks it (Max V3 TB) reads its factory tunings then.
            buds.combine(_showsConnected) { b, shown -> shown && b.isReady && b.chip != null && b.allowsCustomEQ }
                .distinctUntilChanged().filter { it }.collect {
                startupReads = true
                try {
                    // First on the old layout: its settings count saved slots as presets until the slots are known.
                    if (usesOldLayoutSlots(buds.value)) runCatching { session.readOldLayoutSlots() }
                    readMusicLimit()
                    readStockCurves()
                    // The buds keep a custom curve in RAM only: send the active one again.
                    // Reconnected during a test or comparison: that goes on, not the own EQ.
                    if (onlyReads) Unit // [allowWrites] makes up for it
                    else if (hearingSuspended || preview != null) resendLiveCurve()
                    else if (keepActiveCustom()) activeCustomID.value?.let(::customEQ)?.let { send(it) }
                    readSlots()
                    // Personal Tuning over a preset, or a slot that is outdated (then its EQ plays live).
                    if (!onlyReads && activeCustomID.value == null && preview == null) applyHearing()
                    rememberCapabilities()
                } finally { startupReads = false }
            }
        }
        // The transparency level, once per connection after the chip is known (read only).
        viewModelScope.launch {
            buds.combine(_showsConnected) { b, shown -> shown && b.isReady && b.supportsTransparencyGain }
                .distinctUntilChanged().filter { it }.collect {
                session.readTransparencyGain()
                failedRestores = 0
                keepTransparencyLevel()
            }
        }
        session.onSettings = ::keepTransparencyLevel
    }

    fun start() {
        releaseJob?.cancel()
        allowWrites()
        link?.start()
    }

    /**
     * Connected by the battery pop-up just to read what the earbuds play: nobody asked for a change, so nothing is
     * written, not even what the app otherwise sets again after connecting (live EQ, Personal Tuning, transparency level).
     */
    private var onlyReads = false

    /** For the battery pop-up. A connection that is there already, or a screen, stays as it is. */
    fun startReading() {
        val link = link ?: return
        if (uiVisible || (link.isStarted && !onlyReads)) return start()
        releaseJob?.cancel()
        onlyReads = true
        link.start()
    }

    /** The user opened the app or changes something: what was held back follows. */
    private fun allowWrites() {
        if (!onlyReads) return
        onlyReads = false
        if (!buds.value.isReady) return
        viewModelScope.launch {
            // The reads after connecting come first; they need nothing held back any more.
            kotlinx.coroutines.withTimeoutOrNull(10_000) { while (startupReads) delay(100) }
            resendLiveCurve()
            keepTransparencyLevel()
        }
    }

    /** What the earbuds play and are set to, read on this connection. Null: not all of it came. */
    suspend fun readForPopup(): Boolean = kotlinx.coroutines.withTimeoutOrNull(8_000) {
        buds.first { it.isReady && it.settingsCurrent }
        while (startupReads) delay(100) // the slots, whose EQ may be the one playing
        kotlinx.coroutines.withTimeoutOrNull(2_000) { buds.first { !it.supportsTransparencyGain || it.transparencyGain != null } }
        buds.value.let { it.isReady && it.settingsCurrent }
    } ?: false

    // ---- Widget and Quick Settings tile
    //
    // Their taps start [io.github.janhurn9400.flyeq.widget.BudsActionService], which connects if needed, runs the
    // action through the same paths as the screens, and lets go of the channel afterwards (so Flycc can use it),
    // unless a screen is open or a live curve plays: the buds keep that one in RAM only, so the link stays then.

    /** A screen of the app is visible (between the activity's onStart and onStop). */
    var uiVisible = false
        set(value) {
            field = value
            if (value) start() else batteryLog.save()
        }

    /** Battery readings of the connected buds, for remaining time and battery health (Overview › Battery). */
    val batteryLog = BatteryLog(app, isDemo, viewModelScope)

    init {
        // Every battery reading while connected; the log drops repeats itself.
        viewModelScope.launch {
            // The battery page shows the history of the profile shown, also offline.
            currentProfile()?.let { batteryLog.use("profile:${it.id}", it.bluetoothName) }
            // Only for the recognised earbuds shown now, so a reading never lands in another profile's history.
            // Nor one that was read before this connection.
            combine(connection, buds, _showsConnected) { c, b, shown ->
                Triple(shown && c is Connection.Ready && b.isReady && b.batteryCurrent, b.battery, b.noiseControl)
            }
                .collect { (ok, battery, noise) ->
                    val profile = currentProfile()
                    if (!ok || battery == null || profile == null) return@collect
                    batteryLog.use("profile:${profile.id}", profile.bluetoothName)
                    batteryLog.record(battery, noise)
                }
        }
    }

    init {
        // The battery pop-up shows the last noise mode and EQ; the earbuds' signal does not carry them.
        // Dispatched, not at once: the EQs below are not set up yet.
        if (!isDemo) viewModelScope.launch(Dispatchers.Main) {
            combine(_showsConnected, buds, _activeCustomID, _customEQs, _stockCurves) { shown, b, _, _, _ ->
                currentProfile()?.takeIf { shown && b.isReady }?.let { it.id to popupStatus(b) }
            }.distinctUntilChanged().collect { it?.let { (id, status) -> BatteryPopups.setStatus(app, id, status) } }
        }
    }

    fun popupStatus(b: BudsState) = BatteryPopups.Status(b.noiseControl, when (val c = choice(b, live = !onlyReads)) {
        is Choice.Preset -> PopupEQ(presetName(c.preset, b), _stockCurves.value[c.preset]?.responseDB(miniFreqs)?.toList(), centered = true)
        is Choice.Custom -> customEQ(c.id)?.let { PopupEQ(it.name, AirohaPEQ.responseDB(it.bands, miniFreqs).toList(), centered = false) }
        is Choice.Slot -> PopupEQ(app.getString(R.string.popup_slot, c.index), null, centered = false)
        null -> null
    }, transparencyLevel(b), if (b.chip != null && b.deviceInfo != null) b.supportsTransparencyGain else null)
    private var releaseJob: Job? = null

    /** Waits until the buds are connected and known (chip, and the slots on a tested chip); false on timeout. */
    suspend fun awaitReady(timeoutMillis: Long): Boolean = kotlinx.coroutines.withTimeoutOrNull(timeoutMillis) {
        connectedBuds.first { it.isReady && (it.chip != null || it.chipUnknown) }
        // Another profile is shown, or new earbuds wait for "Add": nothing may be sent to these.
        kotlinx.coroutines.withTimeoutOrNull(1_000) { _showsConnected.first { it } } ?: return@withTimeoutOrNull false
        buds.first { it.isReady && (it.chip != null || it.chipUnknown) &&
            ((it.chip?.isVerified != true && !usesOldLayoutSlots(it)) || it.customSlots != null) &&
            (!it.isBES || it.besEQ != null) }
        true
    } ?: false

    /** What FlyEQ can do with earbuds that were just paired. */
    enum class Support { YES, READS_ONLY, NO, NOT_CONNECTED, OTHERS_CONNECTED }

    /**
     * Connects to the earbuds with this [address], which nobody has added yet, just to read what they are; nothing is
     * written. The name is their model's, if known. NO only once they are connected for audio and still gave no answer.
     */
    suspend fun checkSupport(address: String, timeoutMillis: Long): Pair<Support, String?> {
        val link = link ?: return Support.NOT_CONNECTED to null
        startReading()
        var audioSince = 0L
        val end = android.os.SystemClock.elapsedRealtime() + timeoutMillis
        try {
            while (android.os.SystemClock.elapsedRealtime() < end) {
                val new = _newEarbuds.value
                val b = connectedBuds.value
                if (link.connectedAddress.equals(address, ignoreCase = true) && b.isReady && (b.chip != null || b.chipUnknown) && new != null) {
                    // Whether another chip takes settings shows in the settings themselves.
                    kotlinx.coroutines.withTimeoutOrNull(6_000) { connectedBuds.first { it.settingsCurrent || !it.isReady } }
                    val writes = connectedBuds.value.let { !it.chipUnknown && it.writeAccess != io.github.janhurn9400.flyeq.race.WriteAccess.READ_ONLY }
                    return (if (writes) Support.YES else Support.READS_ONLY) to (new.model?.name ?: new.bluetoothName)
                }
                val now = android.os.SystemClock.elapsedRealtime()
                if (link.race.connectedAudio().none { it.address.equals(address, ignoreCase = true) }) audioSince = 0
                else if (audioSince == 0L) audioSince = now
                else if (now - audioSince > 20_000) return if (link.connectedAddress != null && !link.connectedAddress.equals(address, ignoreCase = true)) Support.OTHERS_CONNECTED to null else Support.NO to null
                delay(250)
            }
            return Support.NOT_CONNECTED to null
        } finally {
            if (!uiVisible) releaseWhenIdle(3_000)
        }
    }

    /** Waits until no write of the app is in flight. */
    suspend fun awaitIdle(timeoutMillis: Long = 10_000) {
        kotlinx.coroutines.withTimeoutOrNull(timeoutMillis) {
            combine(_pendingNoise, _pendingEQ, _pendingSlot, _isSendingCustom, _pendingOption) { a, b, c, d, e ->
                a == null && b == null && c == null && !d && e == null
            }.first { it }
        }
    }

    /** The next mode of the tile: noise cancelling → transparency → off → noise cancelling (adaptive goes to off). */
    fun nextNoise(current: NoiseControl?): NoiseControl = when (current) {
        NoiseControl.ANC -> NoiseControl.TRANSPARENCY
        NoiseControl.TRANSPARENCY, NoiseControl.ADAPTIVE -> NoiseControl.OFF
        NoiseControl.OFF, null -> NoiseControl.ANC
    }

    /** Switches to the custom EQ [offset] places from the playing one (wraps around). */
    fun stepCustom(offset: Int) {
        val list = _customEQs.value
        if (list.isEmpty()) return
        val current = (choice(buds.value) as? Choice.Custom)?.id
        val i = list.indexOfFirst { it.id == current }
        val next = if (i < 0) (if (offset >= 0) 0 else list.size - 1) else Math.floorMod(i + offset, list.size)
        applyCustom(list[next].id)
    }

    /** After a widget or tile action: frees the channel a little later, if nothing needs it. */
    fun releaseWhenIdle(delayMillis: Long = 15_000) {
        releaseJob?.cancel()
        releaseJob = viewModelScope.launch {
            delay(delayMillis)
            awaitIdle()
            if (!uiVisible && (onlyReads || _activeCustomID.value == null || session.state.value.isBES) && !session.state.value.exclusive) {
                link?.stop()
                onlyReads = false
            }
        }
    }

    fun permissionGranted() {
        link?.retry()
    }

    fun dismissError() {
        _error.value = null
    }

    /** Read-only report for a GitHub issue (chip, firmware, raw answers, log); null when not connected. */
    suspend fun makeDiagnostics(
        functionTest: io.github.janhurn9400.flyeq.race.FunctionTestReport? = null,
    ): io.github.janhurn9400.flyeq.race.Diagnostics? {
        if (!connectedBuds.value.isReady) return null
        val platform = "Android ${android.os.Build.VERSION.RELEASE} (API ${android.os.Build.VERSION.SDK_INT}), " +
            "${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}, FlyEQ ${BuildConfig.VERSION_NAME}"
        return runCatching { session.collectDiagnostics(platform) }.onFailure { report(it) }.getOrNull()
            ?.let { d -> hrResultValue?.let { d.copy(hrProbe = it.report) } ?: d }
            ?.let { d -> d.copy(model = cloneModelKey(d.chip)?.let { _cloneModels.value[it] } ?: detectedModel()?.id) }
            ?.copy(functionTest = functionTest)
    }

    /** Result of the HR check: whether the buds answered like BullSuper's HR builds, and what goes into the report. */
    data class HRResult(val isHR: Boolean, val answer: Map<String, String>, val report: Map<String, String>)

    private val _hrResult = MutableStateFlow<HRResult?>(null)
    val hrResult: StateFlow<HRResult?> = _hrResult
    private val hrResultValue get() = _hrResult.value

    /**
     * HR check on the connected buds (user's tap, see [SppLink.probeHR]): sends only `AT+CB`. The answer (without
     * serials) is kept for the diagnostics export. Throws with the reason when the channel cannot be opened.
     */
    /** Chip name and SDP cache fit an HR build (nothing sent): the check is offered. */
    fun mightBeHR(chipName: String?): Boolean = HR.mightBeHR(chipName, link?.race?.connectedUuids)

    suspend fun probeHR(): HRResult {
        val text = try {
            if (DemoMode.hr) { delay(800); DEMO_HR_ANSWER }
            else (link ?: throw java.io.IOException("Bluetooth not available")).race.probeHR()
        } catch (e: Exception) {
            _hrResult.value = HRResult(false, emptyMap(), mapOf("AT+CB" to "channel not open: ${e.message ?: e.javaClass.simpleName}"))
            throw e
        }
        val answer = io.github.janhurn9400.flyeq.race.HR.parse(text)
        val result = HRResult(io.github.janhurn9400.flyeq.race.HR.isHR(answer), answer,
            answer.ifEmpty { mapOf("AT+CB" to if (text.isBlank()) "no answer" else "no KEY=value lines") })
        _hrResult.value = result
        return result
    }

    /**
     * Report for earbuds without RACE (read only): the paired audio devices with their cached SDP UUIDs and class.
     * Null in demo mode or without Bluetooth access.
     */
    /** Devices an issue was already opened for (`UnknownDevicesReport.reportKeys`), so the report isn't sent twice. */
    fun reportedUnknown(): Set<String> = ui.getStringSet("reportedUnknownEarbuds", emptySet()) ?: emptySet()

    fun markUnknownReported(keys: List<String>) {
        ui.edit().putStringSet("reportedUnknownEarbuds", reportedUnknown() + keys).apply()
    }

    fun makeUnknownDevicesReport(earbuds: String, clone: String? = null): io.github.janhurn9400.flyeq.race.Diagnostics? {
        if (link == null && !DemoMode.huilian) return null
        val platform = "Android ${android.os.Build.VERSION.RELEASE} (API ${android.os.Build.VERSION.SDK_INT}), " +
            "${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}, FlyEQ ${BuildConfig.VERSION_NAME}"
        val entries = unknownDeviceEntries()
        val report = io.github.janhurn9400.flyeq.race.UnknownDevicesReport(
            methods = buildList {
                add("bonded")
                if (entries.any { probeResults.containsKey(it.first) && it.first !in besProbed && it.first !in bluetrumProbed }) add("huilian-read")
                if (entries.any { it.first in bluetrumProbed }) add("bluetrum-read")
                if (entries.any { it.first in besProbed }) add("bes-read")
            },
            devices = entries.map { (address, d) ->
                val withProbe = probeResults[address]?.let { d.copy(probe = it) } ?: d
                when {
                    address in besProbed && withProbe.probe != null -> withProbe.copy(guess = "bes")
                    address in bluetrumProbed && withProbe.probe != null -> withProbe.copy(guess = "xiaobai")
                    else -> withProbe
                }
            },
            earbuds = earbuds.trim().ifEmpty { null },
            clone = clone,
        )
        return io.github.janhurn9400.flyeq.race.Diagnostics.forUnknownDevices(report, java.time.Instant.now(), platform)
            .copy(model = when {
                entries.any { it.second.guess == "huilian" } -> _cloneModels.value["huilian"]
                entries.any { it.second.guess == "xiaobai" } -> "jenny-pro3-se"
                else -> entries.firstNotNullOfOrNull { io.github.janhurn9400.flyeq.race.CloneModels.detect(it.second) }?.id
            })
    }

    /** Paired audio devices for the report dialog, with their address (memory only, never in the report). */
    fun unknownDeviceEntries(): List<Pair<String, io.github.janhurn9400.flyeq.race.UnknownDevice>> =
        (if (DemoMode.huilian) listOf(DemoHuilian.ADDRESS to DemoHuilian.device) else emptyList()) +
            link?.race?.unknownDeviceEntries().orEmpty()

    /** Results of a read test (Huilian or BES) by device address; memory only, merged into the report as `probe`. */
    private val probeResults = mutableMapOf<String, Map<String, String>>()

    /** Addresses that were probed over BLE GATT as BES (issue #13), so the report records `bes-read`, not `huilian-read`. */
    private val besProbed = mutableSetOf<String>()

    /** Addresses probed as Bluetrum (Pro 3 SE / XiaoBai, issue #11), so the report records `bluetrum-read`. */
    private val bluetrumProbed = mutableSetOf<String>()

    /**
     * Runs the harmless Huilian read test on one connected device (user's tap, see [SppLink.probeHuilian]) and keeps
     * the answers for the report. Returns them readable for the dialog, or throws with the reason.
     */
    suspend fun probeHuilian(address: String): List<SppLink.ProbeAnswer> {
        val answers = try {
            if (DemoMode.huilian && address == DemoHuilian.ADDRESS) DemoHuilian.probe()
            else (link ?: throw java.io.IOException("Bluetooth not available")).race.probeHuilian(address)
        } catch (e: Exception) {
            probeResults[address] = mapOf("SPP" to "could not connect: ${e.message ?: e.javaClass.simpleName}")
            throw e
        }
        probeResults[address] = answers.associate { a ->
            "C0 %02X %s".format(a.cmd, a.label) to (a.raw?.joinToString(" ") { "%02X".format(it) } ?: "no answer")
        }
        return answers
    }

    /**
     * Best-effort BES2600 read test (issue #13) over BLE GATT on one connected device (user's tap, see [SppLink.probeBes])
     * and keeps the answers for the report. Returns the result for the dialog, or throws with the reason.
     */
    suspend fun probeBes(address: String): io.github.janhurn9400.flyeq.bt.BesGatt.Result {
        val link = link ?: throw java.io.IOException("Bluetooth not available")
        val result = try {
            link.race.probeBes(address)
        } catch (e: Exception) {
            probeResults[address] = mapOf("GATT" to "could not connect: ${e.message ?: e.javaClass.simpleName}")
            besProbed.add(address)
            throw e
        }
        probeResults[address] = result.answers.associate { a ->
            val frameHex = a.read.frame.joinToString(" ") { "%02X".format(it) }
            val crcNote = a.crcOk?.let { if (it) " (CRC ✓)" else " (CRC ✗)" } ?: ""
            "${a.read.label} [$frameHex]" to ((a.raw?.joinToString(" ") { "%02X".format(it) } ?: "no answer") + crcNote)
        }
        besProbed.add(address)
        return result
    }

    /**
     * Runs the harmless Bluetrum read test (Pro 3 SE / XiaoBai, issue #11) over classic SPP on one connected device
     * (user's tap, see [SppLink.probeBluetrum]) and keeps the answers for the report. The FOT/OTA magic is never sent.
     * Returns the answers readable for the dialog, or throws with the reason.
     */
    suspend fun probeBluetrum(address: String): List<SppLink.BluetrumAnswer> {
        val answers = try {
            (link ?: throw java.io.IOException("Bluetooth not available")).race.probeBluetrum(address)
        } catch (e: Exception) {
            probeResults[address] = mapOf("SPP" to "could not connect: ${e.message ?: e.javaClass.simpleName}")
            bluetrumProbed.add(address)
            throw e
        }
        probeResults[address] = answers.associate { a ->
            "${a.query} ${a.label}" to (a.raw?.joinToString(" ") { "%02X".format(it) } ?: "no answer")
        }
        bluetrumProbed.add(address)
        return answers
    }

    /** Still no RACE buds some seconds after the search began: the UI offers the report for unknown earbuds. */
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    val offersUnknownReport: StateFlow<Boolean> = connection
        .map { DemoMode.huilian || it == Connection.Searching || it is Connection.Reconnecting }
        .distinctUntilChanged()
        .transformLatest { searching ->
            if (searching) {
                delay(8_000)
                emit(true)
            } else emit(false)
        }
        .stateIn(viewModelScope, SharingStarted.Eagerly, false)

    fun refresh() {
        viewModelScope.launch { runCatching { session.refresh() }.onFailure { report(it) } }
    }

    fun setNoise(value: NoiseControl) {
        if (!canSetNoise(buds.value) || _pendingNoise.value != null || value == buds.value.noiseControl) return
        _pendingNoise.value = value
        viewModelScope.launch {
            try {
                session.setNoiseControl(value)
                _error.value = null
            } catch (e: Exception) {
                report(e)
            } finally {
                _pendingNoise.value = null
            }
        }
    }

    /** [forTest]: the hearing test's own switch; nothing else changes the EQ while it runs. */
    fun setEQ(value: EQPreset, forTest: Boolean = false) {
        val s = buds.value
        if (!canWrite(s) || (hearingSuspended && !forTest)) return
        // Same preset again only when the hearing compensation has to be added or removed.
        if (_pendingEQ.value != null || (value == s.eqPreset && (s.customEQ != null) == hearingBands().isNotEmpty() &&
                _activeCustomID.value == null && activeSlot(s) == null)) return
        _pendingEQ.value = value
        val profile = _currentProfileID.value
        viewModelScope.launch {
            try {
                // A slot being written selects its own EQ at the end: the preset comes after it.
                kotlinx.coroutines.withTimeoutOrNull(IDLE_TIMEOUT) { _pendingSlot.first { it == null } }
                // A custom curve still on its way would land after the preset and override it: drop the queued one
                // and let the one in flight finish first.
                queuedCurve = null
                sendJob?.join()
                session.setEQPreset(value)
                if (_currentProfileID.value != profile) return@launch
                setActive(null)
                _error.value = null
                sendCompensatedPreset(value)
            } catch (e: Exception) {
                report(e)
                // The EQ that played was deleted: nothing to go back to.
                _activeCustomID.value?.let { if (customEQ(it) == null) setActive(null) }
            } finally {
                _pendingEQ.value = null
            }
        }
    }

    // ---- Custom EQ

    /** The shown profile's EQs and tuning ("none": nothing is kept before the first earbuds were added). */
    private var store = CustomEQStore(app, isDemo, _currentProfileID.value ?: "none")
    private val _customEQs = MutableStateFlow(store.load())
    val customEQs: StateFlow<List<CustomEQ>> = _customEQs.asStateFlow()

    /** The user's choice: a custom curve (null = Flycc preset). Re-sent on every connect (the buds keep it in RAM only). */
    private val _activeCustomID = MutableStateFlow(store.activeID?.takeIf { id -> _customEQs.value.any { it.id == id } })
    val activeCustomID: StateFlow<String?> = _activeCustomID.asStateFlow()
    private val _isSendingCustom = MutableStateFlow(false)
    val isSendingCustom: StateFlow<Boolean> = _isSendingCustom.asStateFlow()
    private var queuedCurve: LiveCurve? = null
    /** "Find my sound" plays its variants live; sent again when audio starts, instead of the active EQ. */
    private var preview: LiveCurve? = null
    /** What played when the preview began. A slot is no longer reported as playing once a live curve lies over it. */
    private var beforePreview: Choice? = null
    private var sendJob: Job? = null

    fun customEQ(id: String): CustomEQ? = _customEQs.value.firstOrNull { it.id == id }

    private fun setList(list: List<CustomEQ>) {
        _customEQs.value = list
        store.save(list)
    }

    private fun setActive(id: String?) {
        if (id == null) store.activeOverSelection = null
        // Chosen for earbuds that are not connected: it plays as soon as they connect.
        else if (!_showsConnected.value) store.activeOverSelection = null
        else if (id != _activeCustomID.value) store.activeOverSelection = buds.value.eqSelection
        _activeCustomID.value = id
        store.activeID = id
    }

    /**
     * The buds still play what this app chose last. The live curve lies over the preset or slot they reported when it
     * was chosen; when they report another one now, another device or app chose an EQ meanwhile and the active custom
     * EQ is let go instead of sent over it (two FlyEQs would otherwise take turns overriding each other).
     */
    private fun keepActiveCustom(): Boolean {
        if (_activeCustomID.value == null) return false
        val s = buds.value
        if (s.isBES) {
            // They keep the EQ themselves. Their original one, or a foreign one: chosen elsewhere meanwhile.
            if (s.besEQ == BesEQ.Opened.CHANGED || (s.besEQ == BesEQ.Opened.ORIGINAL && store.activeOverSelection == null)) return true
            setActive(null)
            return false
        }
        val then = store.activeOverSelection ?: return true
        val now = buds.value.eqSelection ?: return true
        if (then == now) return true
        setActive(null)
        return false
    }

    /** Makes a custom curve the active EQ and sends it. */
    fun applyCustom(id: String) {
        val eq = customEQ(id) ?: return
        if (hearingSuspended) return
        // Chosen while a preset switch is still running: right after it, or the preset would win.
        if (_pendingEQ.value != null) return whenIdle { applyCustom(id) }
        val state = budsState(eq, buds.value)
        if (state is BudsSlotState.Saved && canUseSlots(buds.value)) {
            // Stored on the buds (with the current hearing compensation): just switch there, nothing is written. An
            // outdated slot is sent live instead, so what plays is always current.
            selectSlot(state.slot)
            return
        }
        setActive(id)
        pickedDuringSlot = true
        send(eq)
    }

    /** Stores an edited curve; sends it right away when it is the active one (coalesced while dragging). */
    fun updateCustom(eq: CustomEQ) {
        var clean = eq.sanitized
        // Set back to flat by hand: the described changes are gone from the curve, so from the list too.
        if (clean.changes?.hasActive == true && clean.bands.all { it.gain == 0.0 }) clean = clean.copy(changes = null, modeBeforeChanges = null)
        undoWatches?.let { (id, bands) -> if (id == clean.id && bands != clean.bands) dismissUndo() }
        val list = _customEQs.value
        val i = list.indexOfFirst { it.id == clean.id }.takeIf { it >= 0 } ?: return
        setList(list.toMutableList().also { it[i] = clean })
        draftEQs -= clean.id // a real edit: this EQ is kept now
        // Also when it plays from its slot: edits are heard live (the slot is updated with the buds button).
        if (_activeCustomID.value == clean.id || (_activeCustomID.value == null && choice(buds.value) == Choice.Custom(clean.id))) {
            setActive(clean.id)
            if (hearingSuspended) return // plays when the test is over
            pickedDuringSlot = true
            send(clean)
        }
    }

    /** The wish being typed: folding or unfolding the device moves the page, and the text must survive that. */
    var describeDraft: String? = null

    /** Edits the described changes of an EQ; stored and, while it plays, heard at once. */
    fun editDescribed(id: String, change: (List<EQChange>) -> List<EQChange>) {
        val eq = customEQ(id) ?: return
        updateCustom(eq.withChanges(bassRoom(eq.base), change))
    }

    fun removeDescribed(change: String, from: String) {
        val before = customEQ(from) ?: return
        // A row that is swiped away can report it again while it closes: the first undo offer must stay.
        if (before.changes?.changes?.any { it.id == change } != true) return
        editDescribed(from) { list -> list.filter { it.id != change } }
        offerUndoDescribed(getApplication<Application>().getString(R.string.change_removed), before)
    }

    /**
     * Ten seconds to take back what a wish just did to an EQ. Anything else the user does to the EQ meanwhile ends the
     * offer, so an undo never throws away newer work.
     */
    fun offerUndoDescribed(title: String, before: CustomEQ) {
        val after = customEQ(before.id) ?: return
        offerUndo(title) {
            val now = customEQ(before.id)
            if (now != null && now.bands == after.bands) {
                updateCustom(before.copy(slotBands = now.slotBands, slotSource = now.slotSource, slotBase = now.slotBase,
                    slotHearing = now.slotHearing, slotLimit = now.slotLimit, slotCoef = now.slotCoef))
            }
        }
        undoWatches = before.id to after.bands
    }

    // ---- Clean Bass (Max V3 TB; mirror of the Clean Bass part of FlyEQ/Sources/AppModel.swift)
    //
    // EQs play as much quieter as they need to stay below the headphones' music limiter. Only the level that is sent
    // changes: stored and shared EQs and the factory presets stay as they are, nothing is written to the headphones.

    private val _cleanBass = MutableStateFlow(store.cleanBass)
    val cleanBass: StateFlow<Boolean> = _cleanBass.asStateFlow()
    private val _musicLimit = MutableStateFlow(store.musicLimit)
    val musicLimit: StateFlow<Double?> = _musicLimit.asStateFlow()

    /** The switch is offered: a model whose limiter we know, and its limit was read. */
    fun canUseCleanBass(): Boolean = _musicLimit.value != null && hasBassLimiter()

    /** The model with that limiter, unless the headphones themselves say they are another one. */
    fun hasBassLimiter(): Boolean = MusicLimiter.isOffered(myModel(),
        if (buds.value.isReady) detectedModel()?.id else currentProfile()?.detectedModel)

    /** The limit EQs stay below now; null while Clean Bass is off or not available, and during the hearing test. */
    fun headroomLimit(): Double? = if (_cleanBass.value && !hearingSuspended && canUseCleanBass()) _musicLimit.value else null

    /** The Max V3 TB bass fix: reading, backup and the write itself. */
    val bassFix = BassFix(this, viewModelScope)
    internal val currentStore: CustomEQStore get() = store
    internal fun text(id: Int): String = app.getString(id)

    /** The link's id of the connected earbuds, local only. */
    internal fun linkDeviceID(): String? = linkID(DemoMode.name)

    /**
     * A write to the limiter ended. The headphones use the new limit only after a restart, so EQs keep the level for the
     * old one until the next connection reads it ([readMusicLimit]): no jump in volume while music plays. The fix only
     * helps with headroom, so Clean Bass goes on with it, and off with the way back: without the fix it costs a lot of
     * loudness (its switch stays free). [fixed]: what was written, null after a failure.
     */
    internal suspend fun limiterWritten(fixed: Boolean?) {
        if (_musicLimit.value == null) readMusicLimit()
        if (fixed != null && fixed != _cleanBass.value) setCleanBass(fixed) else applyHearing()
        if (DemoMode.max) demo?.let { restartDemo(it) }
    }

    /** The simulated headphones restart by themselves after a write, as real ones do in their case. */
    private fun restartDemo(buds: DemoBuds) {
        if (!bassFix.state.value.needsRestart) return
        DemoMax.keep(buds, app)
        viewModelScope.launch {
            // As if put into the case and taken out again, see [RestartGuide].
            kotlinx.coroutines.delay(9_000)
            buds.disconnect()
            kotlinx.coroutines.delay(27_000)
            buds.reconnect()
        }
    }

    /** Clean Bass will use this limit once the headphones were restarted after a write; null when no restart is due. */
    fun limitAfterRestart(): Double? = bassFix.state.value.takeIf { it.needsRestart }?.reading?.agent
        ?.let(MusicLimiter::parse)?.limitDB?.takeIf { it != _musicLimit.value }

    private val _bassFixSuggested = MutableStateFlow(store.bassFixSuggested)
    /** The note that suggests the bass fix was closed for these headphones, or its page was opened. */
    val bassFixSuggested: StateFlow<Boolean> = _bassFixSuggested.asStateFlow()

    fun closeBassFixSuggestion() {
        store.bassFixSuggested = true
        _bassFixSuggested.value = true
    }

    // ---- The headphones' stored colour (Max V3 TB)

    private val _isWritingColor = MutableStateFlow(false)
    val isWritingColor: StateFlow<Boolean> = _isWritingColor.asStateFlow()

    fun canWriteColor(s: BudsState): Boolean = canWrite(s) && hasBassLimiter() && s.canSetHeadsetColor

    /** Writes the real colour to the headphones; [done] gets what went wrong. The old one is kept in the profile first. */
    fun writeColor(color: HeadsetColor, done: (String?) -> Unit) {
        val id = _connectedProfileID.value
        val before = reportedColor(buds.value)
        if (!canWriteColor(buds.value) || _isWritingColor.value || id == null || before == null) return done(text(R.string.cw_connect))
        _isWritingColor.value = true
        viewModelScope.launch {
            updateProfile(id) { if (it.originalColor == null) it.copy(originalColor = before.id) else it }
            val problem = try {
                session.setHeadsetColor(color)
                // The headphones say it themselves now.
                updateProfile(id) { it.copy(reportedColor = color.id, color = null) }
                null
            } catch (e: Exception) {
                message(e)
            } finally {
                _isWritingColor.value = false
            }
            done(problem)
        }
    }

    fun setCleanBass(on: Boolean) {
        if (on == _cleanBass.value) return
        _cleanBass.value = on
        store.cleanBass = on
        applyHearing()
    }

    /** Reads the limiter before anything is sent (read only). When the read fails, the last known limit stays. */
    private suspend fun readMusicLimit() {
        val s = buds.value
        if (!hasBassLimiter() || s.chip?.isVerified == true || s.settings?.hasFullFlyccLayout == true) return
        // Written, but they still play with the old limit.
        if (bassFix.state.value.needsRestart && _musicLimit.value != null) return
        val profile = _currentProfileID.value
        val limiter = runCatching { session.readMusicLimiter() }.getOrElse { return }
        // Null: read, but not the layout we know. Then the switch goes away instead of using an old value.
        val limit = limiter?.limitDB
        if (_currentProfileID.value != profile || limit == _musicLimit.value) return
        _musicLimit.value = limit
        store.musicLimit = limit
    }

    /** Clean Bass (or the bass fix) changed what this EQ's level has to be since its slot was written. */
    fun slotLevelChanged(eq: CustomEQ): Boolean {
        val limit = headroomLimit()
        if (eq.slotLimit == limit) return false
        val side = listOf(eq.bands to 0.0)
        return sharedHeadroom(side, eq.base, eq.slotLimit) != sharedHeadroom(side, eq.base, limit)
    }

    /**
     * How much quieter this EQ plays because of Clean Bass (≤ 0; 0 when it needs nothing or its base is unknown). From
     * the target curve, within the fit's error of what is sent.
     */
    fun headroom(bands: List<PEQBand>, base: EQPreset?, limit: Double? = headroomLimit()): Double =
        sharedHeadroom(listOf(bands to 0.0), base, limit)

    /** For "more bass" while Clean Bass is on: where the curve still has room below the limiter. Null: the plain lift. */
    fun bassRoom(base: EQPreset?): BassRoom? {
        val limit = headroomLimit() ?: return null
        val curve = base?.let { _stockCurves.value[it] ?: return null }
        return BassRoom(curve, hearingBands(), limit)
    }

    /** The headroom both sides of a comparison (bands, trim) share, so they stay equally loud. */
    private fun sharedHeadroom(sides: List<Pair<List<PEQBand>, Double>>, base: EQPreset?, limit: Double? = headroomLimit()): Double {
        if (limit == null) return 0.0
        val curve = base?.let { _stockCurves.value[it] ?: return 0.0 }
        val need = sides.minOf { (bands, trim) ->
            val target = PEQFit.targetDB(curve, bands + hearingBands())
            MusicHeadroom.trim(DoubleArray(target.size) { target[it] + trim }, limit)
        }
        // The master gain ends at -12 dB: two sides must not run into it differently (1.5 dB are left for the level
        // match of the fit).
        val floor = if (sides.size > 1) AirohaPEQ.MASTER_MIN + 1.5 - sides.minOf { it.second } else AirohaPEQ.MASTER_MIN
        return maxOf(need, minOf(0.0, floor))
    }

    /** Room for one more own EQ; otherwise says why not (the one limit for every way of adding one). */
    fun canAddEQ(): Boolean = _customEQs.value.size < MAX_EQS

    private fun checkRoom(): Boolean {
        if (!hasProfile()) {
            _error.value = getApplication<Application>().getString(R.string.profile_connect_first)
            return false
        }
        if (canAddEQ()) return true
        _error.value = getApplication<Application>().getString(R.string.import_full, MAX_EQS)
        return false
    }

    /**
     * The factory tuning that plays now, the starting point of a new EQ: the base of the EQ playing (live or from its
     * slot), else the preset the buds report. Null (flat) when it plays without a base, or on chips whose factory
     * tunings the app cannot read, where a base could not be sent anyway.
     */
    fun currentBase(): EQPreset? {
        val s = buds.value
        if (s.isReady && s.chip != null && !s.allowsCustomEQ) return null
        return when (val c = choice(s)) {
            is Choice.Preset -> c.preset
            is Choice.Custom -> customEQ(c.id)?.base
            is Choice.Slot -> null // another app's curve, the factory tuning already inside
            null -> EQPreset.SL_EQ
        }
    }

    /** A new flat EQ on top of what plays now (also when an EQ plays from its slot). */
    /** What a wish names as its base ("mir gefällt Pure Voice, aber …"). */
    sealed interface NamedBase {
        data class Preset(val preset: EQPreset) : NamedBase
        data object Flat : NamedBase
        /** A preset other earbuds have, not these. */
        data class Unavailable(val name: String) : NamedBase
    }

    /** Preset names the tuner listens for: those of the user's earbuds, and known ones of others for an honest answer. */
    fun tunerPresetNames(s: BudsState): List<String> =
        (availablePresets(s).map { presetName(it, s) } + EQPreset.entries.map { it.displayName } +
            CloneModels.all.flatMap { it.presetNames.orEmpty() }).distinctBy { it.lowercase() }

    fun namedBase(intent: io.github.janhurn9400.flyeq.race.EQTuner.Intent, s: BudsState): NamedBase? {
        val name = intent.base?.takeIf { intent.mode == io.github.janhurn9400.flyeq.race.EQTuner.Mode.BUILD } ?: return null
        if (io.github.janhurn9400.flyeq.race.EQTuner.isFlat(name)) return NamedBase.Flat
        availablePresets(s).firstOrNull { presetName(it, s).equals(name, ignoreCase = true) }?.let { return NamedBase.Preset(it) }
        return if (tunerPresetNames(s).any { it.equals(name, ignoreCase = true) }) NamedBase.Unavailable(name) else null
    }

    /** Stores an EQ described on another base than the open one's as a new EQ and plays it; the open one stays as it is. */
    fun addDescribed(eq: CustomEQ): String? {
        if (!checkRoom()) return null
        val clean = eq.sanitized
        setList(_customEQs.value + clean)
        endPreview()
        applyCustom(clean.id)
        return clean.id
    }

    fun newCustom(): String? {
        if (!checkRoom()) return null
        val c = getApplication<Application>()
        var n = _customEQs.value.size + 1
        while (_customEQs.value.any { it.name == c.getString(R.string.my_eq, n) }) n++
        val eq = CustomEQ.new(c.getString(R.string.my_eq, n), currentBase())
        choice(buds.value)?.let { playedBeforeDraft[eq.id] = it }
        setList(_customEQs.value + eq)
        draftEQs += eq.id // not kept unless the user actually changes something
        return eq.id
    }

    /** The draft that was dropped last: its editor still shows it while the page slides away. */
    var discardedDraft: String? = null
        private set

    /**
     * An EQ editor closed. If "New EQ" made this EQ and nobody touched it (still flat and simple), it goes again, so
     * opening "New EQ" and leaving saves nothing. What played before plays again. Mirror of the iOS app.
     */
    fun discardUntouchedDraft(id: String) {
        if (!draftEQs.remove(id)) return
        val before = playedBeforeDraft.remove(id)
        val eq = customEQ(id)?.takeIf(::isUntouched) ?: return
        discardedDraft = id
        val back = when (before) {
            is Choice.Custom -> customEQ(before.id) != null
            is Choice.Slot -> canWrite(buds.value)
            else -> false // a factory tuning: deleting goes back to it
        }
        if (choice(buds.value) == Choice.Custom(id) && back) {
            setList(_customEQs.value - eq)
            setActive(null)
            restore(before)
        } else deleteCustom(id, undoable = false)
    }

    /** Before another profile is shown: new EQs nobody touched do not stay behind in this one. */
    private fun discardUntouchedDrafts() {
        val gone = draftEQs.filter { id -> customEQ(id)?.let(::isUntouched) == true }
        draftEQs.clear()
        playedBeforeDraft.clear()
        if (gone.isEmpty()) return
        setList(_customEQs.value.filter { it.id !in gone })
        if (_activeCustomID.value in gone) setActive(null)
    }

    private fun isUntouched(eq: CustomEQ) = eq.mode == EQMode.BASIC && eq.found == null && eq.bands.all { it.gain == 0.0 }

    fun renameCustom(id: String, name: String) {
        draftEQs -= id
        val trimmed = name.take(MAX_NAME_LENGTH)
        setList(_customEQs.value.map { if (it.id == id) it.copy(name = trimmed) else it })
    }

    /** Renames the connected earbuds themselves (the name they store, Flycc's rename); errors surface like other writes. */
    fun renameDevice(name: String) {
        viewModelScope.launch { runCatching { session.renameDevice(name) }.onFailure { report(it) } }
    }

    /** Switches one of the writable "More from the Earbuds" features; one write at a time, errors surface like other writes. */
    fun setExtraFeature(setting: ExtraSetting, on: Boolean) {
        if (extraFeatureJob?.isActive == true) return
        extraFeatureJob = viewModelScope.launch {
            runCatching { session.setExtraFeature(setting, on) }.onFailure { report(it) }
        }
    }

    // Shared presets (step 5): received by link, QR code or file, shown for confirmation before anything is stored.

    /** A preset waiting for confirmation (import sheet). */
    private val _incomingPreset = MutableStateFlow<SharedPreset?>(null)
    val incomingPreset: StateFlow<SharedPreset?> = _incomingPreset.asStateFlow()
    /** What an EQ text import left out or changed, shown in the preview. */
    private val _incomingNote = MutableStateFlow<String?>(null)
    val incomingNote: StateFlow<String?> = _incomingNote.asStateFlow()
    private fun offer(p: SharedPreset?, note: String? = null) {
        if (p != null && !hasProfile()) {
            _error.value = getApplication<Application>().getString(R.string.profile_connect_first)
            return
        }
        _incomingNote.value = note; _incomingPreset.value = p
    }

    /** A collection of EQs from another device, waiting for confirmation. */
    data class IncomingLibrary(
        val library: PresetLibrary, val warn: Boolean, val existing: Int,
        /** The other device's Personal Tuning, when it can come along (own transfer, differs from the one here). */
        val tuning: PresetLibrary.Tuning? = null,
        /** This device has a Personal Tuning of its own, which taking the other one replaces. */
        val replacesTuning: Boolean = false,
    ) {
        val count get() = library.presets.size
        val new get() = count - existing
        val canAdd get() = new > 0 || tuning != null
        /** The tuning needs its own button: it would replace this device's, or the collection did not come as a transfer. */
        val tuningOnRequest get() = replacesTuning || warn
        /** Tuning the main button takes along. */
        val confirmTuning get() = if (tuningOnRequest && new > 0) null else tuning
    }
    private val _incomingLibrary = MutableStateFlow<IncomingLibrary?>(null)
    val incomingLibrary: StateFlow<IncomingLibrary?> = _incomingLibrary.asStateFlow()
    fun dismissIncoming() { offer(null); _incomingLibrary.value = null }

    /** A preset from the gallery: the same import preview as a link or file. */
    fun showIncoming(preset: SharedPreset) { offer(preset) }

    private val ui = app.getSharedPreferences("ui", 0)

    /**
     * The model the user picked from the community table ([CloneModels]) or [CloneModels.UNKNOWN], per key: the chip
     * family (e.g. "AB1562AE") or the detection guess ("huilian"). Goes into the diagnostics report; on a model marked
     * `liveEQ` it also unlocks the live custom EQ.
     */
    private val _cloneModels = MutableStateFlow(loadCloneModels())

    /**
     * The model choices of the profile shown (`cloneModel.<chip>@<profile>`): earbuds with the same chip can be
     * different models. Huilian buds (the unknown-earbuds report) have no profile and keep one choice.
     */
    private fun loadCloneModels(): Map<String, String> {
        val suffix = _currentProfileID.value?.let { "@$it" }
        return ui.all.mapNotNull { (k, v) ->
            if (!k.startsWith("cloneModel.") || v !is String) return@mapNotNull null
            val key = k.removePrefix("cloneModel.")
            when {
                key == "huilian" -> key to v
                suffix == null -> if ('@' in key) null else key to v
                key.endsWith(suffix) -> key.removeSuffix(suffix) to v
                else -> null
            }
        }.toMap()
    }
    val cloneModels: StateFlow<Map<String, String>> = _cloneModels.asStateFlow()
    /**
     * The model the user picked in the community table ([CloneModels] id), for the chip connected now or, offline, the
     * only one ever picked.
     */
    fun myModel(): String? {
        if (isDemo) DemoMode.model?.let { return it }
        val picked = _cloneModels.value
        val shown = _showsConnected.value
        val chip = if (shown) buds.value.chip?.name else currentProfile()?.chip ?: buds.value.chip?.name
        cloneModelKey(chip)?.let { key ->
            picked[key]?.takeIf { CloneModels.model(it) != null }?.let { return it }
            // Offline, what the profile's earbuds gave away last time (the connected ones may be others).
            (if (shown) detectedModel()?.id else currentProfile()?.detectedModel)?.let { return it }
            // A chip only one model uses needs no question.
            return CloneModels.candidates(chip).singleOrNull()?.id
        }
        return picked.values.filter { CloneModels.model(it) != null }.toSet().singleOrNull()
    }

    /**
     * Where a shared EQ is made: the picked model's name, else the chip (never the Bluetooth name, which often holds the
     * owner's name), and the fingerprint of the factory tuning it builds on. Null before the buds were read.
     */
    /**
     * The model the buds give away themselves (Flycc's project id, the firmware's project number), null unless exactly one
     * of the chip's models fits.
     */
    fun detectedModel(): CloneModel? = connectedBuds.value.let { CloneModels.detect(it.chip?.name, it.chip?.firmware, it.deviceInfo) }

    /** Over-ear headphones (a "Max" model picked in the table): one battery, no case lid. */
    fun isHeadphones(): Boolean = CloneModels.model(myModel())?.headphones == true

    fun reportedColor(s: BudsState): HeadsetColor? =
        if (s.isReady) HeadsetColor.read(s.settings?.raw, s.deviceInfo) else null

    /** The colour to show, for headphones only: picked in the profile menu, reported now, or reported last time. */
    fun budsColor(s: BudsState, profile: DeviceProfile?): HeadsetColor? = if (!isHeadphones()) null
        else HeadsetColor.of(profile?.color) ?: reportedColor(s) ?: HeadsetColor.of(profile?.reportedColor)

    /** Picks the colour FlyEQ shows (null: the one the headphones report). Nothing is written to them. */
    fun pickColor(profile: String, color: HeadsetColor?) = updateProfile(profile) { it.copy(color = color?.id) }

    /** The model a received EQ was made on, when that is known to be another one than the user's. */
    fun otherModel(preset: SharedPreset): CloneModel? {
        val mine = myModel() ?: return null
        val theirs = CloneModels.model(preset.origin?.model) ?: return null
        return theirs.takeIf { it.id != mine && !preset.isMadeFor(mine, _stockCurves.value) }
    }

    /**
     * Which models to ask about where the model matters (sharing, the gallery's "My earbuds"): only while the user has not
     * answered for this chip and the chip fits more than one model.
     */
    fun modelQuestion(): Pair<String, List<CloneModel>>? {
        val chip = buds.value.chip?.name
        if (!buds.value.isReady) return null
        val key = cloneModelKey(chip) ?: return null
        val candidates = CloneModels.candidates(chip)
        return if (candidates.size > 1 && detectedModel() == null && _cloneModels.value[key].isNullOrEmpty()) key to candidates else null
    }

    /** The chip of the earbuds shown, not of other ones connected meanwhile. */
    fun shownChipName(): String? = buds.value.chip?.name ?: currentProfile()?.chip

    fun presetOrigin(base: EQPreset?): SharedPreset.Origin? {
        val m = CloneModels.model(myModel())
        val device = m?.name ?: cloneModelKey(shownChipName()) ?: return null
        return SharedPreset.Origin(device, base?.let { _stockCurves.value[it]?.fingerprint }, m?.id)
    }

    init {
        // Declared after `_cloneModels`, which it reads. The session asks whether the picked model has its live EQ
        // confirmed (Max V3 TB): follow chip, what the buds give away about their model, choice, and the profile shown
        // (earbuds that were just added are the shown ones only from then on).
        viewModelScope.launch {
            val identity = buds.map { Triple(it.chip?.name, it.chip?.firmware, it.deviceInfo?.getOrNull(1)) }.distinctUntilChanged()
            combine(identity, _cloneModels, _showsConnected, _currentProfileID) { _, _, _, _ ->
                modelHasLiveEQ()
            }.distinctUntilChanged().collect { session.setLiveEQUnlocked(it) }
        }
    }

    fun chooseCloneModel(key: String, id: String) {
        _cloneModels.value = _cloneModels.value + (key to id)
        val profile = _currentProfileID.value
        ui.edit().putString(if (key == "huilian" || profile == null) "cloneModel.$key" else "cloneModel.$key@$profile", id).apply()
    }
    private val _shareAuthor = MutableStateFlow(ui.getString("shareAuthor", "") ?: "")
    val shareAuthor: StateFlow<String> = _shareAuthor.asStateFlow()
    fun setShareAuthor(a: String) {
        _shareAuthor.value = a.take(SharedPreset.MAX_NAME_LENGTH)
        ui.edit().putString("shareAuthor", _shareAuthor.value).apply()
    }

    fun setTheme(id: String, theme: Int) {
        setList(_customEQs.value.map { if (it.id == id) it.copy(theme = theme) else it })
    }

    /**
     * A `flyeq://preset`, `flyeq://library` or AirReps Studio sound link. Only parses and validates; nothing is stored or sent yet.
     * `transfer`: opened from "Transfer to another device"; a collection that arrives any other way comes with a warning.
     */
    fun openLink(link: String, transfer: Boolean = false) = receive(transfer) {
        if (PresetLibrary.isLibraryLink(link)) return@receive receive(PresetLibrary.fromLink(link), transfer)
        if (transfer) throw PresetError.NotAPreset
        if (EQTextImport.studioLink(link) != null) return@receive importEQText(link)
        offer(SharedPreset.fromLink(link))
    }

    /**
     * A `.flyeq` or `.flyeqlib` file (content of at most 512 KB), or a text file with Equalizer APO / AutoEQ filters
     * ([name]: the file name without extension, the EQ's name then).
     */
    fun openFile(data: ByteArray, transfer: Boolean = false, name: String? = null) = receive(transfer) {
        val single = runCatching { SharedPreset.fromFileData(data) }
        if (single.isSuccess && !transfer) { offer(single.getOrThrow()); return@receive }
        val library = runCatching { PresetLibrary.fromFileData(data) }
        if (library.isSuccess) return@receive receive(library.getOrThrow(), transfer)
        if (!transfer) {
            val text = String(data, Charsets.UTF_8)
            if (runCatching { EQTextImport.parse(text) }.isSuccess) { importEQText(text, name); return@receive }
        }
        throw if (transfer) PresetError.NotAPreset else single.exceptionOrNull()!!
    }

    /**
     * Equalizer APO / AutoEQ / Squiglink filters or an AirReps Studio code, as text (pasted or from a file). Like every
     * import it only fills the preview; nothing is stored or sent before the user confirms.
     */
    fun importEQText(text: String?, name: String? = null) {
        val c = getApplication<Application>()
        if (text.isNullOrBlank()) { _error.value = c.getString(R.string.eq_text_empty); return }
        try {
            val r = EQTextImport.parse(text, name)
            val parts = mutableListOf(c.getString(if (r.source != EQTextImport.Source.AIRREPS_CODE) R.string.eq_text_from_filters
                else if (r.preset.base == null) R.string.eq_text_from_code else R.string.eq_text_from_code_factory))
            if (r.dropped > 0) parts += c.resources.getQuantityString(R.plurals.eq_text_dropped, r.dropped, r.dropped)
            if (r.unsupported > 0) parts += c.resources.getQuantityString(R.plurals.eq_text_unsupported, r.unsupported, r.unsupported)
            if (r.switchedOff > 0) parts += c.resources.getQuantityString(R.plurals.eq_text_off, r.switchedOff, r.switchedOff)
            if (r.preamp != null) parts += c.getString(R.string.eq_text_preamp)
            offer(r.preset, parts.joinToString(" "))
        } catch (f: EQTextImport.Failure) {
            _error.value = c.getString(when (f.id) {
                "graphicEQ" -> R.string.eq_text_graphic
                "onlyUnsupported" -> R.string.eq_text_unsupported_only
                "brokenCode" -> R.string.eq_text_broken_code
                "tooLong" -> R.string.eq_text_too_long
                else -> R.string.eq_text_nothing
            })
        }
    }

    fun reportImportError(message: String) { _error.value = message }

    private fun receive(transfer: Boolean, block: () -> Unit) {
        try {
            block()
        } catch (e: PresetError) {
            _error.value = if (transfer && e is PresetError.NotAPreset) getApplication<Application>().getString(R.string.import_not_transfer)
            else presetMessage(e)
        }
    }

    private fun receive(library: PresetLibrary, transfer: Boolean) {
        if (!hasProfile()) {
            _error.value = getApplication<Application>().getString(R.string.profile_connect_first)
            return
        }
        // Personal Tuning when it differs from the one here. Outside "Transfer to another device" (a collection that came
        // the preset way) it is only ever taken with its own button, never by default.
        val tuning = library.tuning?.takeIf { it != _hearing.value?.transferTuning() }
        _incomingLibrary.value = IncomingLibrary(library, warn = !transfer, existing = library.presets.count(::hasEQ),
            tuning = tuning, replacesTuning = tuning != null && _hearing.value != null)
    }

    fun presetMessage(e: PresetError): String {
        val c = getApplication<Application>()
        return when (e) {
            PresetError.NotAPreset -> c.getString(R.string.import_not_preset)
            PresetError.Checksum -> c.getString(R.string.import_checksum)
            is PresetError.UnsupportedVersion -> c.getString(R.string.import_newer, e.version)
            is PresetError.Invalid -> c.getString(R.string.import_invalid, e.why)
        }
    }

    /**
     * All own EQs for another device, with this device's Personal Tuning (the same person: the other device should
     * sound the same, and slots saved with it baked in are recognised there); null without any EQ.
     */
    fun libraryForTransfer(): PresetLibrary? = _customEQs.value.takeIf { it.isNotEmpty() }
        ?.let { list -> PresetLibrary(list.take(PresetLibrary.MAX_COUNT).map { it.shared(null) }, _hearing.value?.transferTuning()) }

    /** An EQ with this name and curve is already in the app. */
    private fun hasEQ(p: SharedPreset): Boolean {
        val eq = CustomEQ.from(p)
        return _customEQs.value.any { it.name == eq.name && it.bands == eq.bands && it.base == eq.base && it.mode == eq.mode }
    }

    private fun uniqueName(name: String): String {
        var n = name
        var i = 2
        while (_customEQs.value.any { it.name == n }) n = "$name ${i++}"
        return n
    }

    /** Stores a confirmed preset as a new custom EQ (name made unique). */
    fun importPreset(p: SharedPreset): String? {
        offer(null)
        if (!checkRoom()) return null
        val eq = CustomEQ.from(p).let { it.copy(name = uniqueName(it.name)) }
        setList(_customEQs.value + eq)
        viewModelScope.launch { matchSlotsByCurve() }
        return eq.id
    }

    /**
     * Adds the EQs that are not in the app yet, and with [tuning] the other device's Personal Tuning. Nothing is
     * written to the buds: EQs already there are recognised (also those saved with that tuning baked in).
     */
    fun importLibrary(library: PresetLibrary, tuning: PresetLibrary.Tuning? = null) {
        _incomingLibrary.value = null
        if (!hasProfile()) return
        val before = _hearing.value
        if (tuning != null) setHearing(HearingCompensation.fromTransfer(tuning))
        val added = mutableListOf<String>()
        for (p in library.presets) {
            if (hasEQ(p) || !canAddEQ()) continue
            val eq = CustomEQ.from(p).let { it.copy(name = uniqueName(it.name)) }
            setList(_customEQs.value + eq)
            added += eq.id
        }
        if (added.isEmpty() && tuning == null) return
        viewModelScope.launch { matchSlotsByCurve() }
        val c = getApplication<Application>()
        offerUndo(when {
            added.isEmpty() -> c.getString(R.string.tuning_taken)
            tuning != null -> c.getString(R.string.import_added_with_tuning, added.size)
            else -> c.resources.getQuantityString(R.plurals.import_added, added.size, added.size)
        }) {
            // One of them plays: back to its factory tuning, like after deleting it.
            val playing = _customEQs.value.firstOrNull { it.id in added && choice(buds.value) == Choice.Custom(it.id) }
            setList(_customEQs.value.filter { it.id !in added })
            playing?.let(::leaveDeleted)
            if (tuning != null) whenIdle { setHearing(before) }
        }
    }

    fun duplicateCustom(id: String) {
        val eq = customEQ(id) ?: return
        if (!checkRoom()) return
        val copy = CustomEQ(name = getApplication<Application>().getString(R.string.eq_copy, eq.name), bands = eq.bands,
            mode = eq.mode, tone = eq.tone, base = eq.base, theme = eq.theme,
            changes = eq.changes, modeBeforeChanges = eq.modeBeforeChanges)
        // Right below the original: at the end of a long list the copy went unnoticed.
        setList(_customEQs.value.flatMap { if (it.id == id) listOf(it, copy) else listOf(it) })
    }

    /** Deletes a curve; undoable for a while. If it was playing, the buds go back to its factory tuning. */
    // ---- Hearing test

    /** The factory tuning the hearing test plays through: what plays now, without the user's own changes. */
    fun hearingTestBase(): EQPreset = when (val c = choice(buds.value)) {
        is Choice.Preset -> c.preset
        is Choice.Custom -> customEQ(c.id)?.base ?: EQPreset.SL_EQ
        else -> buds.value.eqPreset ?: EQPreset.SL_EQ
    }

    /**
     * The hearing test plays the factory tuning [preset] live (`0x0E03`), without the compensation. No preset switch
     * on the buds: switching while their audio stream starts hung the firmware (AB1571AM, Mac and Android,
     * 2026-12-06). Falls back to the preset switch when the factory curve is unknown.
     */
    fun playForHearingTest(preset: EQPreset) {
        if (_stockCurves.value[preset] == null) { setEQ(preset, forTest = true); return }
        hearingTestPreset = preset
        send(CustomEQ(name = "", bands = emptyList(), mode = EQMode.GRAPHIC, base = preset))
    }

    // ---- Find my sound

    /**
     * Plays a "Find my sound" setting (bass, vocals, treble, [SoundAxes]) on the factory tuning [base] live, with the hearing compensation on
     * top, [trim] dB quieter (A/B level matching). [other]: the side it is compared with, so both keep the same headroom. Stays the live curve until [endPreview], also when audio starts.
     */
    fun previewSound(tone: List<Double>, base: EQPreset, trim: Double = 0.0, other: Pair<List<Double>, Double>? = null) {
        val eq = CustomEQ(name = "", bands = SoundAxes.bands(tone), mode = EQMode.GRAPHIC, base = base)
        val sides = listOfNotNull(eq.bands to trim, other?.let { SoundAxes.bands(it.first) to it.second })
        startPreview(LiveCurve(eq, trim + sharedHeadroom(sides, base), ownHeadroom = false))
    }

    /**
     * Result page of a found EQ: plays the EQ [id] or its factory tuning, both at the level of the quieter one.
     * `null` ends the comparison and plays the EQ as usual.
     */
    fun compareFound(id: String, factory: Boolean?) {
        val eq = customEQ(id) ?: run { endPreview(); return } // deleted meanwhile
        if (factory == null) { endPreview(); applyCustom(id); return }
        val flat = CustomEQ(name = "", bands = ToneEQ.bands(listOf(0.0, 0.0, 0.0)), mode = EQMode.BASIC, base = eq.base)
        val trims = PreferenceSearch.levelTrims(AirohaPEQ.responseDB(eq.bands, PEQFit.grid), AirohaPEQ.responseDB(flat.bands, PEQFit.grid))
        val shared = sharedHeadroom(listOf(eq.bands to trims.first, flat.bands to trims.second), eq.base)
        startPreview(if (factory) LiveCurve(flat, trims.second + shared, false) else LiveCurve(eq, trims.first + shared, false))
    }

    /** Plays a Tuner curve live (RAM, `0x0E03`) through the same approved path as any custom EQ — not saved to the
     * buds or the library. [stopPreview] puts the previous sound back. False when the earbuds take none now. */
    fun previewTunerLive(eq: CustomEQ): Boolean {
        if (!canWrite(buds.value) || hearingSuspended) return false
        startPreview(LiveCurve(eq))
        return true
    }

    private fun startPreview(curve: LiveCurve) {
        if (preview == null) beforePreview = choice(buds.value)
        preview = curve
        send(curve)
    }

    /** Ends a preview and plays what played before it (or what was chosen meanwhile). */
    fun stopPreview() {
        val before = endPreview()
        restore(choice(buds.value) ?: before)
    }

    /** The preview is over; what plays next is up to the caller ([restore] or [applyCustom]). Returns what played before. */
    fun endPreview(): Choice? {
        val before = beforePreview
        preview = null
        beforePreview = null
        return before
    }

    /** Something plays now (a hint for the UI: the buds take a live curve only while audio streams). */
    /** Something plays now. Screenshot mode (`--es demoName`) pretends it does, so no "start your music" hints show. */
    fun isMusicPlaying(): Boolean = DemoMode.screenshots ||
        getApplication<Application>().getSystemService(AudioManager::class.java).isMusicActive

    /** Stores the result of "Find my sound" ([SoundAxes]) as a graphic EQ on [base] and plays it. */
    fun addFoundEQ(tone: List<Double>, base: EQPreset, chosen: List<Double>? = null): String? {
        if (!checkRoom()) return null
        val c = getApplication<Application>()
        fun name(n: Int) = if (n == 1) c.getString(R.string.my_sound) else c.getString(R.string.my_sound_n, n)
        var n = 1
        while (_customEQs.value.any { it.name == name(n) }) n++
        val eq = CustomEQ(name = name(n), bands = SoundAxes.bands(tone), mode = EQMode.GRAPHIC, base = base).sanitized
            .copy(found = FoundSound(tone, base, System.currentTimeMillis(), tuningBands(), chosen = chosen))
        setList(_customEQs.value + eq)
        endPreview()
        applyCustom(eq.id)
        return eq.id
    }

    /** The reads after connecting still run. */
    private var startupReads = false

    /** The limiter's data from both cups: not in the middle of other commands, and asked for again when an answer is missing. */
    suspend fun readLimiterData(onRetry: (Exception?) -> Unit): MusicLimiterReading {
        for (i in 0 until 150) {
            if (buds.value.isReady && (startupReads || isSendingCommands())) kotlinx.coroutines.delay(100) else break
        }
        return session.readMusicLimiterBothCups(attempts = 3, onRetry = onRetry)
    }

    /** An EQ command is on its way (preset, live curve, slot or noise control). */
    fun isSendingCommands(): Boolean = _pendingEQ.value != null || _pendingNoise.value != null ||
        _pendingSlot.value != null || _isSendingCustom.value

    /** Compares what both ear cups have stored (read only), after whatever else is being sent. */
    suspend fun compareSides(onFound: (SidesReport) -> Unit): SidesReport {
        repeat(150) { if (buds.value.isReady && isSendingCommands()) delay(100) }
        return session.compareSides(onFound = onFound)
    }

    /** Plays [choice] again (after the hearing test, or when it was cancelled or its result discarded). */
    fun restore(choice: Choice?) {
        when (choice) {
            // The buds still have this preset; the test only laid a live curve over it: send it again with the
            // compensation (or back to the plain preset when it is off).
            is Choice.Preset -> if (choice.preset == buds.value.eqPreset && _activeCustomID.value == null) applyHearing()
                else setEQ(choice.preset)
            is Choice.Custom -> applyCustom(choice.id)
            is Choice.Slot -> whenIdle { selectSlot(choice.index) }
            null -> Unit
        }
    }

    /** Hearing compensation from the hearing test, laid over every EQ while enabled. */
    private val _hearing = MutableStateFlow(store.hearing)
    val hearing: StateFlow<HearingCompensation?> = _hearing.asStateFlow()
    /** The hearing test runs: it plays the factory tuning without the compensation, and no EQ can be chosen. */
    var hearingSuspended = false
        set(value) {
            field = value
            if (!value) hearingTestPreset = null
        }
    /** The factory tuning the hearing test plays live, sent again when the earbuds reconnect or their audio restarts. */
    private var hearingTestPreset: EQPreset? = null

    fun setHearing(value: HearingCompensation?) {
        val old = _hearing.value
        _hearing.value = value
        store.hearing = value
        if (old?.enabled != value?.enabled || old?.bands != value?.bands) {
            applyHearing()
            // A slot saved with this compensation baked in (on another device) can be recognised now.
            viewModelScope.launch { matchSlotsByCurve() }
        }
    }

    /** The bands added on top of every EQ now (empty when off, during the hearing test, or without a result). */
    fun hearingBands(): List<PEQBand> {
        val h = _hearing.value
        return if (hearingSuspended || h == null || !h.enabled) emptyList() else h.bands
    }

    /** Personal Tuning as it plays outside the hearing test (empty when off or without a result). */
    fun tuningBands(): List<PEQBand> = _hearing.value?.takeIf { it.enabled }?.bands ?: emptyList()

    /**
     * A found sound was chosen with another Personal Tuning than the one playing now (switched, changed strength or a
     * new test): the two now add up, or the sound misses what the tuning used to give. 1 dB anywhere counts.
     */
    fun tuningChanged(found: FoundSound): Boolean {
        val then = found.tuning ?: return false
        val f = SoundMatch.frequencies
        val a = AirohaPEQ.responseDB(then, f)
        val b = AirohaPEQ.responseDB(tuningBands(), f)
        return a.indices.any { kotlin.math.abs(a[it] - b[it]) >= 1.0 }
    }

    /**
     * Hearing compensation needs the live EQ and the factory curves for presets: verified chips, and chips whose live
     * EQ is unlocked (their factory tunings come from the old layout). Not on BES2600 earbuds yet: they store every EQ
     * sent, and the level match of the comparisons was never tried.
     */
    fun canUseHearing(s: BudsState) = canWrite(s) && s.allowsCustomEQ && !s.isBES

    /** Sends what plays now again, with or without the hearing compensation (it was switched or changed). */
    fun applyHearing() {
        val s = buds.value
        if (!canWrite(s) || _pendingEQ.value != null || hearingSuspended) return
        if (preview != null) return resendLiveCurve() // the comparison goes on, now with the changed tuning
        val active = _activeCustomID.value
        val slot = activeSlot(s)
        when {
            active != null -> applyCustom(active)
            // A slot written with another compensation plays live until it is updated (buds button).
            slot != null -> slotOwner(slot)?.let { if (budsState(it, s) != BudsSlotState.Saved(slot.index)) applyCustom(it.id) }
            else -> s.eqPreset?.let { p ->
                if (hearingBands().isEmpty()) { if (s.customEQ != null) setEQ(p) } else sendCompensatedPreset(p)
            }
        }
    }

    /** Noise control after the EQ command (so the two do not overlap); outlives the screen that asked. */
    fun setNoiseLater(value: NoiseControl) {
        viewModelScope.launch { delay(600); awaitIdle(); setNoise(value) }
    }

    /** A factory preset plus the hearing compensation, sent live (needs the preset's factory curve). */
    private fun sendCompensatedPreset(preset: EQPreset) {
        if (hearingBands().isEmpty() || _stockCurves.value[preset] == null) return
        send(CustomEQ(name = "", bands = emptyList(), mode = EQMode.GRAPHIC, base = preset))
    }

    /**
     * [undoable] false (making room for a new EQ, confirmed in its own dialog): gone at once, as undo would bring the
     * list over the limit again.
     */
    fun deleteCustom(id: String, undoable: Boolean = true) {
        val list = _customEQs.value
        val index = list.indexOfFirst { it.id == id }.takeIf { it >= 0 } ?: return
        val eq = list[index]
        val playing = choice(buds.value) == Choice.Custom(id)
        val slot = if (canUseSlots(buds.value)) savedSlot(eq, buds.value) else null
        setList(list - eq)
        if (playing || _activeCustomID.value == id) leaveDeleted(eq)
        val profile = _currentProfileID.value
        // The slot is freed (flat curve) only when the undo time is up, and only if it still holds this curve.
        val commit = {
            val now = buds.value.customSlots?.firstOrNull { it.index == slot?.index }
            if (slot != null && _currentProfileID.value == profile && canUseSlots(buds.value) && now?.content == slot.content &&
                now.coef.contentEquals(slot.coef) && slotOwner(now) == null) freeSlot(slot.index)
        }
        if (!undoable) return whenIdle(commit)
        offerUndo(getApplication<Application>().getString(R.string.eq_deleted, eq.name), commit = commit) {
            if (_customEQs.value.any { it.id == id }) return@offerUndo
            setList(_customEQs.value.toMutableList().also { it.add(minOf(index, it.size), eq) })
            // Not under the switch to the factory tuning that deleting started: it would be ignored.
            if (playing) whenIdle { applyCustom(id) }
        }
    }

    /** The EQ that plays was deleted: its factory tuning plays instead (a slot reports no preset). */
    private fun leaveDeleted(eq: CustomEQ) {
        setEQ(eq.base ?: buds.value.eqPreset ?: EQPreset.SL_EQ)
        // Not connected (the live curve was RAM only), or the earbuds are busy with something else.
        if (_pendingEQ.value == null && _activeCustomID.value == eq.id) setActive(null)
    }

    /** Runs [action] once no preset switch or slot write is on its way (at once when there is none), for this profile only. */
    private fun whenIdle(action: () -> Unit) {
        if (_pendingEQ.value == null && _pendingSlot.value == null) return action()
        val profile = _currentProfileID.value
        viewModelScope.launch {
            kotlinx.coroutines.withTimeoutOrNull(IDLE_TIMEOUT) {
                combine(_pendingEQ, _pendingSlot) { a, b -> a == null && b == null }.first { it }
            }
            if (_currentProfileID.value == profile) action()
        }
    }

    /**
     * What is sent: the factory tuning plus [user] (own bands and the hearing compensation), fitted into ≤ 10 bands,
     * and the master gain that keeps it at the factory tuning's level.
     */
    /**
     * [trim]: extra master gain (≤ 0), so two A/B variants play equally loud. [limit]: the music limiter to stay below
     * (Clean Bass); the master gain goes down as far as that needs.
     */
    private fun curveToSend(user: List<PEQBand>, base: StockCurve?, trim: Double = 0.0, limit: Double? = null): Pair<List<PEQBand>, Double> {
        val b = when {
            base != null -> PEQFit.tuned(base, user)
            user.size in 1..AirohaPEQ.MAX_BANDS && user.all { it.isPlainPeaking } -> user
            // More than 10 bands, shelves or switched-off bands: the library takes only peaking bands, so fit.
            else -> PEQFit.fit(PEQFit.targetDB(null, user), AirohaPEQ.MAX_BANDS)
        }
        val matched = PEQFit.levelMatchedMaster(b, PEQFit.targetDB(base, user))
        val master = (matched + minOf(0.0, trim)).coerceIn(AirohaPEQ.MASTER_MIN, AirohaPEQ.MASTER_MAX)
        if (limit == null) return b to master
        return b to (master + MusicHeadroom.trim(b, master, limit)).coerceIn(AirohaPEQ.MASTER_MIN, AirohaPEQ.MASTER_MAX)
    }

    /** [ownHeadroom]: Clean Bass lowers it by what this curve needs; a comparison already holds the shared amount in [trim]. */
    private data class LiveCurve(val eq: CustomEQ, val trim: Double = 0.0, val ownHeadroom: Boolean = true)

    private fun send(eq: CustomEQ) = send(LiveCurve(eq))

    /** Sends the newest curve; while one is in flight only the latest waiting curve is kept. */
    private fun send(curve: LiveCurve) {
        // re-sent on connect; chips whose EQ format is unknown (Max V3 TB) get presets only, like read-only ones.
        if (onlyReads || !canWrite(buds.value) || !buds.value.allowsCustomEQ) return
        // Not between the steps of a slot write: sent right after it ([slotDone]).
        if (_pendingSlot.value != null) { resendAfterSlot = true; return }
        queuedCurve = curve
        if (sendJob?.isActive == true) return
        _isSendingCustom.value = true
        sendJob = viewModelScope.launch {
            while (true) {
                val (next, trim, ownHeadroom) = queuedCurve ?: break
                queuedCurve = null
                if (buds.value.isBES) {
                    // The earbuds store every EQ, so only the one a slider rests on goes out.
                    delay(350)
                    if (queuedCurve == null) sendBes(next)
                    continue
                }
                val base = next.base?.let { _stockCurves.value[it] }
                if (next.base != null && base == null) {
                    _error.value = getApplication<Application>().getString(
                        if (buds.value.allowsCustomEQ) R.string.error_stock_pending else R.string.error_stock_unknown)
                }
                val extra = hearingBands()
                val limit = if (ownHeadroom) headroomLimit() else null
                val (bands, master) = withContext(Dispatchers.Default) { curveToSend(next.bands + extra, base, trim, limit) }
                try {
                    try {
                        session.setCustomEQ(bands, master)
                    } catch (_: BudsError.Timeout) {
                        delay(400) // one retry: a single missed answer should not show an error
                        session.setCustomEQ(bands, master)
                    }
                    if (base != null || next.base == null) _error.value = null
                } catch (_: BudsError.Rejected) {
                    // Refused while no audio streams to the buds (their sound processor is idle): not an error,
                    // audioStarted() sends it again once something plays.
                } catch (e: Exception) {
                    report(e)
                }
            }
            _isSendingCustom.value = false
        }
    }

    private suspend fun sendBes(eq: CustomEQ) = try {
        session.setBesEQ((eq.bands + hearingBands()).filter { it.enabled }, flat = eq.base == null)
        _error.value = null
    } catch (e: Exception) {
        report(e)
    }

    // ---- BES2600 (they keep one EQ themselves; no slots)

    /**
     * The saved EQ of one BES2600 pair. It stays when the profile is deleted: the earbuds may still hold one of ours.
     */
    private fun besBackup(id: String): BesEQ.Backup? =
        app.getSharedPreferences(BES_PREFS, android.content.Context.MODE_PRIVATE).getString(id, null)?.let { text ->
            runCatching {
                val o = org.json.JSONObject(text)
                fun list(key: String) = o.getJSONArray(key).let { a -> List(a.length()) { a.getString(it) } }
                BesEQ.Backup(o.getString("original"), list("ours"), list("replaced"))
            }.getOrNull()
        }

    /** On the disk before anything is written to the earbuds, hence `commit`. */
    private fun saveBesBackup(id: String, backup: BesEQ.Backup): Boolean {
        val text = org.json.JSONObject().put("original", backup.original).put("ours", org.json.JSONArray(backup.ours))
            .put("replaced", org.json.JSONArray(backup.replaced)).toString()
        return app.getSharedPreferences(BES_PREFS, android.content.Context.MODE_PRIVATE).edit().putString(id, text).commit() &&
            besBackup(id) == backup
    }

    /** The connected earbuds are reached over the BES channel (also when they answer nothing). */
    val linkIsBES: Boolean get() = link?.bes != null

    /** The earbuds shown have a BES2600: one EQ, which they keep themselves. */
    fun isBES(s: BudsState): Boolean = s.isBES || (s.chip == null && shownChipName() == BesControl.CHIP_NAME)

    fun canSetNoise(s: BudsState): Boolean = canWrite(s) && (!s.isBES || Bes.Setting.NOISE in s.besWritable)

    /** The EQ from another app that a BES2600 pair holds becomes its original one. */
    fun adoptBesEQ() {
        if (!canWrite(buds.value) || sendJob?.isActive == true || _pendingEQ.value != null || !session.adoptBesEQ()) return
        setActive(null)
        viewModelScope.launch { readStockCurves() }
    }

    // ---- Slots on the buds
    //
    // Own EQs live in the app; the four slots on the buds are copies that play without the app and survive a restart.
    // The buds button in an EQ's row writes or updates it. Curves other apps stored are not listed; they only come up
    // when a slot has to be replaced. Mirror of the slot part of FlyEQ/Sources/AppModel.swift.

    sealed interface BudsSlotState {
        /** Slots not read (not connected, or a chip whose layout is unknown). */
        data object Unknown : BudsSlotState
        data object AppOnly : BudsSlotState
        data class Saved(val slot: Int) : BudsSlotState
        /** On the buds, but edited since. */
        data class Outdated(val slot: Int) : BudsSlotState
        data object Saving : BudsSlotState
    }

    /** What the EQ list shows as selected. */
    sealed interface Choice {
        data class Preset(val preset: EQPreset) : Choice
        data class Custom(val id: String) : Choice
        /** A slot no EQ of the app matches (saved by another app). */
        data class Slot(val index: Int) : Choice
    }

    private val _pendingSlot = MutableStateFlow<Int?>(null)
    val pendingSlot: StateFlow<Int?> = _pendingSlot.asStateFlow()
    /** A live curve was held back because a slot was being written. */
    private var resendAfterSlot = false
    /** The user chose or edited an EQ since the slot write began: that one plays afterwards, not the slot. */
    private var pickedDuringSlot = false

    private fun slotDone() {
        _pendingSlot.value = null
        if (!resendAfterSlot) return
        resendAfterSlot = false
        resendLiveCurve()
    }

    /** A slot was selected: it plays, unless the user chose something else meanwhile. */
    private fun slotPlays() {
        if (pickedDuringSlot && _activeCustomID.value != null) store.activeOverSelection = buds.value.eqSelection
        else setActive(null)
    }
    private val _savingEQ = MutableStateFlow<String?>(null)
    val savingEQ: StateFlow<String?> = _savingEQ.asStateFlow()

    /** All four slots are taken: the user picks which one to replace (the EQ's id). */
    private val _slotChoice = MutableStateFlow<String?>(null)
    val slotChoice: StateFlow<String?> = _slotChoice.asStateFlow()
    fun dismissSlotChoice() { _slotChoice.value = null }

    /**
     * The old-layout slot path (Max V3 TB): live EQ unlocked, but neither a verified AB157x chip nor the full Flycc
     * layout. Slots live under `0xF27C + i`, hold no band data, and are written to both cups.
     */
    fun usesOldLayoutSlots(s: BudsState) =
        s.isReady && !s.isBES && s.allowsCustomEQ && s.chip?.isVerified != true && s.settings?.hasFullFlyccLayout != true

    fun canUseSlots(s: BudsState) =
        canWrite(s) && (s.chip?.isVerified == true || usesOldLayoutSlots(s)) && !s.customSlots.isNullOrEmpty() && _pendingSlot.value == null &&
            !hearingSuspended

    /** [live] false: without the app's live EQ, which these earbuds were not sent since they connected. */
    fun choice(s: BudsState, live: Boolean = true): Choice? {
        _pendingEQ.value?.let { return Choice.Preset(it) }
        if (live) _activeCustomID.value?.let { return Choice.Custom(it) }
        activeSlot(s)?.let { slot -> return slotOwner(slot)?.let { Choice.Custom(it.id) } ?: Choice.Slot(slot.index) }
        return s.eqPreset?.let { Choice.Preset(it) }
    }

    /** The slot the buds play from (selected and not overridden by a live curve). */
    private fun activeSlot(s: BudsState): CustomSlot? {
        if (s.customEQ != null) return null
        val sel = s.eqSelection ?: return null
        return s.customSlots?.firstOrNull { it.selection == sel }
    }

    /**
     * The app's EQ whose curve is on this slot: the one FlyEQ saved there, or, for an EQ without factory base,
     * identical values.
     */
    fun slotOwner(slot: CustomSlot): CustomEQ? {
        slot.coef?.let { coef -> val hex = coef.hex(); return _customEQs.value.firstOrNull { it.slotCoef == hex } }
        val bands = (slot.content as? CustomSlotContent.Bands)?.bands ?: return null
        val list = _customEQs.value
        return list.firstOrNull { it.slotBands == bands }
            ?: list.firstOrNull { it.base == null && PEQSlots.decodeUI(PEQSlots.uiData(it.bands)) == bands }
    }

    fun savedSlot(eq: CustomEQ, s: BudsState): CustomSlot? = s.customSlots?.firstOrNull { slotOwner(it)?.id == eq.id }

    fun budsState(eq: CustomEQ, s: BudsState): BudsSlotState {
        if (_savingEQ.value == eq.id) return BudsSlotState.Saving
        if ((s.chip?.isVerified != true && !usesOldLayoutSlots(s)) || s.customSlots == null) return BudsSlotState.Unknown
        val slot = savedSlot(eq, s) ?: return BudsSlotState.AppOnly
        // Also outdated when the hearing compensation or the headroom changed since the slot was written (baked in).
        val current = (slot.coef == null && eq.slotBands == null) ||
            (eq.slotSource == eq.bands && eq.slotBase == eq.base && (eq.slotHearing ?: emptyList()) == hearingBands() &&
                !slotLevelChanged(eq))
        return if (current) BudsSlotState.Saved(slot.index) else BudsSlotState.Outdated(slot.index)
    }

    /** "On the buds" block (at most four); without a connection the last known state is used. */
    fun isOnBuds(eq: CustomEQ, s: BudsState): Boolean = when (budsState(eq, s)) {
        is BudsSlotState.Saved, is BudsSlotState.Outdated -> true
        BudsSlotState.Unknown, BudsSlotState.Saving -> eq.slotBands != null || eq.slotCoef != null
        BudsSlotState.AppOnly -> false
    }

    private suspend fun readSlots() {
        if (usesOldLayoutSlots(buds.value)) {
            repeat(2) { if (buds.value.customSlots == null) runCatching { session.readOldLayoutSlots() } }
            return matchSlotsByCoef()
        }
        if (buds.value.chip?.isVerified != true) return
        repeat(2) { if (buds.value.customSlots == null) runCatching { session.readSlots() } }
        matchSlotsByCurve()
    }

    /** [matchSlotsByCurve] for the old layout: compares the stored coefficients instead of the bands. */
    private suspend fun matchSlotsByCoef() {
        val hearing = hearingBands()
        // Also the limits before and after the bass fix: another device may have saved the slot on the other side of it.
        val limits = _musicLimit.value?.let { now -> listOf(null, now) + listOf(-5.0, 0.0).filter { it != now } } ?: listOf(null)
        val variants = (if (hearing.isEmpty()) listOf(emptyList()) else listOf(emptyList(), hearing)).flatMap { extra -> limits.map { extra to it } }
        for (eq in _customEQs.value.filter { savedSlot(it, buds.value) == null }) {
            val open = buds.value.customSlots.orEmpty().filter { it.coef != null && slotOwner(it) == null }.map { it.coef!!.hex() }
            if (open.isEmpty()) return
            val curve = eq.base?.let { _stockCurves.value[it] }
            if (eq.base != null && curve == null) continue
            for ((extra, limit) in variants) {
                val coef = withContext(Dispatchers.Default) {
                    runCatching {
                        val (bands, master) = curveToSend(eq.bands + extra, curve, limit = limit)
                        OldLayoutSlots.coefficientData(bands, master).hex()
                    }.getOrNull()
                }
                if (coef == null || coef !in open) continue
                setList(_customEQs.value.map {
                    if (it.id == eq.id) it.copy(slotCoef = coef, slotSource = eq.bands, slotBase = eq.base,
                        slotHearing = extra.ifEmpty { null }, slotLimit = limit) else it
                })
                break
            }
        }
    }

    /**
     * Recognises slots that hold an EQ FlyEQ saved on another device (or before a reinstall): the curve on the buds
     * is recomputed from the EQ and the factory tuning, the same way it was saved. Nothing is written.
     */
    private suspend fun matchSlotsByCurve() {
        if (usesOldLayoutSlots(buds.value)) return matchSlotsByCoef()
        val slots = buds.value.customSlots ?: return
        val open = slots.filter { slotOwner(it) == null }.mapNotNull { (it.content as? CustomSlotContent.Bands)?.bands }
        if (open.isEmpty()) return
        // Saved with or without the hearing compensation baked in (it goes along while it is on).
        val hearing = hearingBands()
        val variants = if (hearing.isEmpty()) listOf(emptyList()) else listOf(emptyList(), hearing)
        // Also EQs whose recorded slot was overwritten since (by another device) and EQs without factory base.
        for (eq in _customEQs.value.filter { savedSlot(it, buds.value) == null }) {
            val curve = eq.base?.let { _stockCurves.value[it] }
            if (eq.base != null && curve == null) continue
            for (extra in variants) {
                val stored = withContext(Dispatchers.Default) {
                    PEQSlots.decodeUI(PEQSlots.uiData(curveToSend(eq.bands + extra, curve).first))
                } ?: continue
                if (stored !in open || slots.any { slotOwner(it) != null && it.content == CustomSlotContent.Bands(stored) }) continue
                if (customEQ(eq.id)?.let { savedSlot(it, buds.value) } != null) break
                setList(_customEQs.value.map {
                    if (it.id == eq.id) it.copy(slotBands = stored, slotSource = eq.bands, slotBase = eq.base,
                        slotHearing = extra.ifEmpty { null }) else it
                })
                break
            }
        }
    }

    /** The buds button: its own slot, else a free one, else the user picks one to replace. */
    fun writeToBuds(id: String) {
        val eq = customEQ(id) ?: return
        val s = buds.value
        if (!canUseSlots(s)) return
        savedSlot(eq, s)?.let { return saveToSlot(id, it.index) }
        val slots = s.customSlots!!
        slots.firstOrNull { it.content.isFree }?.let { return saveToSlot(id, it.index) }
        // A second copy of a curve that is already in another slot loses nothing when overwritten.
        slots.firstOrNull { isDuplicate(it, slots) }?.let { return saveToSlot(id, it.index) }
        _slotChoice.value = id
    }

    /** One of the four slots as the list shows it. */
    sealed interface SlotEntry {
        val slot: CustomSlot
        data class Own(override val slot: CustomSlot, val eq: CustomEQ) : SlotEntry
        /** A curve FlyEQ did not save (Flycc, another app). */
        data class Foreign(override val slot: CustomSlot, val bands: List<PEQBand>) : SlotEntry
        /** Saved, but the layout could not be read. */
        data class Unknown(override val slot: CustomSlot) : SlotEntry
        data class Free(override val slot: CustomSlot) : SlotEntry
    }

    /** All four slots in order (copies of a curve shown above count as free); null while they are not known (not read, or a chip whose layout is unknown). */
    fun slotEntries(s: BudsState): List<SlotEntry>? {
        if (s.chip?.isVerified != true && !usesOldLayoutSlots(s)) return null
        val slots = s.customSlots ?: return null
        return slots.map { slot ->
            val c = slot.content
            when {
                // A second copy of a curve shown above is overwritten like a free slot, so it is shown as one.
                c.isFree || isDuplicate(slot, slots) -> SlotEntry.Free(slot)
                else -> slotOwner(slot)?.let { SlotEntry.Own(slot, it) }
                    ?: if (c is CustomSlotContent.Bands) SlotEntry.Foreign(slot, c.bands) else SlotEntry.Unknown(slot)
            }
        }
    }

    /** Plays a slot that no EQ of the app owns (stored there by Flycc or another app). */
    fun playSlot(index: Int) {
        if (_pendingEQ.value != null || !canUseSlots(buds.value)) return
        selectSlot(index)
    }

    /**
     * Turns a curve stored by another device or app into an own EQ (flat base, the stored bands). It then owns that
     * slot; nothing is written. While the hearing compensation is on, this device's compensation is taken out again:
     * what is left is the EQ as if the compensation did not exist, as shared presets are, and it is not added twice
     * when the EQ plays. The level stored with the curve cannot be read back, so it may play a little louder or
     * quieter when sent live.
     */
    fun importSlot(index: Int) {
        val slot = buds.value.customSlots?.firstOrNull { it.index == index } ?: return
        val bands = (slot.content as? CustomSlotContent.Bands)?.bands ?: return
        if (!checkRoom()) return
        val c = getApplication<Application>()
        var name = c.getString(R.string.slot_import_name, index + 1)
        var n = 2
        while (_customEQs.value.any { it.name == name }) name = c.getString(R.string.slot_import_name, index + 1) + " ${n++}"
        val hearing = hearingBands()
        val own = if (hearing.isEmpty()) bands else withoutHearing(bands, hearing)
        val eq = CustomEQ(name = name, bands = own, mode = io.github.janhurn9400.flyeq.race.EQMode.PARAMETRIC, base = null).sanitized
        setList(_customEQs.value + eq.copy(slotBands = bands, slotSource = eq.bands, slotBase = null,
            slotHearing = hearing.ifEmpty { null }))
    }

    /**
     * [stored] minus the hearing compensation, fitted back into the bands the buds take. A peaking filter with the
     * negated gain undoes one with the same frequency and Q, so the target is exact; only the fit approximates.
     */
    private fun withoutHearing(stored: List<PEQBand>, hearing: List<PEQBand>): List<PEQBand> {
        val inverse = hearing.map { PEQBand(it.frequency, -it.gain, it.q) }
        return PEQFit.fit(PEQFit.targetDB(null, stored + inverse), AirohaPEQ.MAX_BANDS, stored, 120)
    }

    /** Frees a slot (flat curve). The caller confirms first: a curve from another app is gone afterwards. */
    fun clearSlot(index: Int) {
        if (!canUseSlots(buds.value)) return
        freeSlot(index)
    }

    /** The same curve as a slot with a lower number. */
    private fun isDuplicate(slot: CustomSlot, slots: List<CustomSlot>): Boolean =
        slot.content is CustomSlotContent.Bands && slots.any { it.index < slot.index && it.content == slot.content }

    /** For the replace dialog: what a slot holds now. */
    fun slotDescription(slot: CustomSlot): String {
        val c = getApplication<Application>()
        return slotOwner(slot)?.let { c.getString(R.string.slot_swap_with, slot.index + 1, it.name) }
            ?: c.getString(R.string.slot_replace_foreign, slot.index + 1)
    }

    /** Stores the curve the app also sends live (factory base + own bands, fitted) on the buds and activates it. */
    fun saveToSlot(id: String, index: Int) {
        val eq = customEQ(id) ?: return
        _slotChoice.value = null
        if (!canUseSlots(buds.value) || _pendingEQ.value != null) return
        val replaced = buds.value.customSlots?.firstOrNull { it.index == index }?.let(::slotOwner)?.takeIf { it.id != id }
        _pendingSlot.value = index
        pickedDuringSlot = false
        _savingEQ.value = id
        viewModelScope.launch {
            try {
                queuedCurve = null
                sendJob?.join()
                storeInSlot(eq, index, select = true)
                slotPlays()
                _error.value = null
                if (replaced != null) {
                    offerUndo(getApplication<Application>().getString(R.string.slot_replaced, replaced.name)) {
                        whenIdle { saveToSlot(replaced.id, index) }
                    }
                }
            } catch (e: Exception) {
                report(e)
            } finally {
                _savingEQ.value = null
                slotDone()
            }
        }
    }

    /**
     * Writes [eq] to slot [index] as it sounds now (factory base, own bands and, while it is on, the hearing
     * compensation baked in, so the slot plays it without the app) and records what the slot holds.
     */
    private suspend fun storeInSlot(eq: CustomEQ, index: Int, select: Boolean) {
        // Never without the factory tuning it builds on: the slot would hold something else than what is shown. (A base
        // these earbuds do not have plays as the own curve alone, live as well.)
        eq.base?.let { if (_stockCurves.value[it] == null && it in availablePresets(buds.value)) readStockCurve(it) }
        val base = eq.base?.let { _stockCurves.value[it] }
        val hearing = hearingBands()
        val limit = headroomLimit()
        val (fitted, master) = withContext(Dispatchers.Default) { curveToSend(eq.bands + hearing, base, limit = limit) }
        if (usesOldLayoutSlots(buds.value)) {
            // This layout keeps only coefficients: remember those to recognise the slot.
            session.saveOldLayoutSlot(index, fitted, master, select)
            val coef = buds.value.customSlots?.firstOrNull { it.index == index }?.coef?.hex()
            setList(_customEQs.value.map {
                when {
                    it.id == eq.id -> it.copy(slotCoef = coef, slotBands = null, slotSource = eq.bands, slotBase = eq.base,
                        slotHearing = hearing.ifEmpty { null }, slotLimit = limit)
                    coef != null && it.slotCoef == coef -> it.copy(slotCoef = null)
                    else -> it
                }
            })
            return
        }
        // Exactly what the buds will hold (two decimals), so the slot can be matched to this EQ later.
        val stored = PEQSlots.decodeUI(PEQSlots.uiData(fitted)) ?: throw BudsError.Rejected
        session.saveSlot(index, stored, master, select)
        setList(_customEQs.value.map {
            when {
                it.id == eq.id -> it.copy(slotBands = stored, slotSource = eq.bands, slotBase = eq.base,
                    slotHearing = hearing.ifEmpty { null })
                it.slotBands == stored -> it.copy(slotBands = null)
                else -> it
            }
        })
    }

    /**
     * EQs on the buds that are outdated only because Personal Tuning (switched, strength, new test) or their level for
     * Clean Bass ([slotLevelChanged]) changed since they were written: the buds play them with the old tuning when FlyEQ is not connected.
     */
    fun slotsWithOldTuning(s: BudsState): List<Pair<CustomEQ, Int>> {
        if (!canUseSlots(s)) return emptyList()
        return _customEQs.value.mapNotNull { eq ->
            val st = budsState(eq, s) as? BudsSlotState.Outdated ?: return@mapNotNull null
            if (eq.slotSource == eq.bands && eq.slotBase == eq.base) eq to st.slot else null
        }
    }

    /** Writes those slots again with the tuning playing now. What plays stays: a slot that was playing is selected again. */
    fun updateSlotsForTuning() {
        val s = buds.value
        val todo = slotsWithOldTuning(s)
        if (todo.isEmpty() || _pendingSlot.value != null || _pendingEQ.value != null) return
        val playing = (choice(s) as? Choice.Custom)?.let { c -> todo.firstOrNull { it.first.id == c.id }?.second }
        _pendingSlot.value = todo.first().second
        pickedDuringSlot = false
        viewModelScope.launch {
            var apply = false
            try {
                queuedCurve = null
                sendJob?.join()
                for ((eq, index) in todo) {
                    _pendingSlot.value = index
                    _savingEQ.value = eq.id
                    storeInSlot(eq, index, select = false)
                }
                // Writing goes back to the selection the buds had, without the live curve: play on as before.
                val active = _activeCustomID.value?.let(::customEQ)
                when {
                    playing != null -> { sessionSelectSlot(playing); slotPlays() }
                    active != null -> send(active)
                    else -> apply = true
                }
                _error.value = null
            } catch (e: Exception) {
                report(e)
            } finally {
                _savingEQ.value = null
                slotDone()
            }
            if (apply) applyHearing()
        }
    }

    /** Selects a slot on the buds, through the keys of whichever layout is connected. */
    private suspend fun sessionSelectSlot(index: Int) =
        if (usesOldLayoutSlots(buds.value)) session.selectOldLayoutSlot(index) else session.selectSlot(index)

    /** Plays a slot (stored on the buds, stays after a restart). */
    private fun selectSlot(index: Int) {
        if (!canUseSlots(buds.value) || _pendingEQ.value != null) return
        _pendingSlot.value = index
        pickedDuringSlot = false
        viewModelScope.launch {
            try {
                queuedCurve = null
                sendJob?.join()
                sessionSelectSlot(index)
                slotPlays()
                _error.value = null
            } catch (e: Exception) {
                report(e)
            } finally {
                slotDone()
            }
        }
    }

    /** Frees a slot: a flat curve on AB157x (these buds cannot delete one), off the list on the old layout. */
    private fun freeSlot(index: Int) {
        if (!canUseSlots(buds.value)) return
        _pendingSlot.value = index
        // Writing switches to the slot and back, which drops a live curve (own EQ, compensated preset): what should
        // play is sent again afterwards.
        resendAfterSlot = true
        viewModelScope.launch {
            try {
                sendJob?.join()
                if (usesOldLayoutSlots(buds.value)) session.resetOldLayoutSlot(index) else session.resetSlot(index)
            } catch (e: Exception) {
                report(e)
            } finally {
                slotDone()
            }
        }
    }

    // ---- Undo

    /** The last destructive action, undoable for [UNDO_MILLIS]. Only one at a time: a new one finalises the previous. */
    class UndoOffer(val title: String, val until: Long, val undo: () -> Unit, val commit: (() -> Unit)?)

    private val _undo = MutableStateFlow<UndoOffer?>(null)
    val undoOffer: StateFlow<UndoOffer?> = _undo.asStateFlow()
    /** The EQ and curve the offer is about: another edit of that EQ ends it ([offerUndoDescribed]). */
    private var undoWatches: Pair<String, List<PEQBand>>? = null

    fun offerUndo(title: String, commit: (() -> Unit)? = null, undo: () -> Unit) {
        undoWatches = null
        _undo.value?.commit?.invoke()
        val offer = UndoOffer(title, System.currentTimeMillis() + UNDO_MILLIS, undo, commit)
        _undo.value = offer
        viewModelScope.launch {
            delay(UNDO_MILLIS)
            if (_undo.value === offer) {
                _undo.value = null
                undoWatches = null
                offer.commit?.invoke()
            }
        }
    }

    fun performUndo() {
        val offer = _undo.value ?: return
        _undo.value = null
        undoWatches = null
        offer.undo()
    }

    fun dismissUndo() {
        val offer = _undo.value ?: return
        _undo.value = null
        undoWatches = null
        offer.commit?.invoke()
    }

    /**
     * Names by the picked model where the table knows them (Flycc's names differ per model, the buds only report the
     * index), else Flycc's names on tested chips, else neutral numbers.
     */
    fun presetName(preset: EQPreset, state: BudsState): String =
        if (isBES(state)) getApplication<Application>().getString(R.string.bes_original_eq)
        else CloneModels.model(myModel())?.presetNames?.getOrNull(preset.raw)
            ?: if (state.chip?.isVerified ?: (currentProfile()?.chip?.let { ChipInfo(it, null).isVerified } == true)) preset.displayName
            else getApplication<Application>().getString(io.github.janhurn9400.flyeq.R.string.preset_number, preset.raw + 1)

    private suspend fun readStockCurves() {
        val chip = buds.value.chip ?: return
        // AB157x keys on verified chips, the old layout on chips whose live EQ is unlocked (e.g. the Max V3 TB).
        if (!buds.value.allowsCustomEQ) return
        if (buds.value.isBES) {
            // Their own EQ, already read and saved on this device.
            val own = session.besOriginalEQ() ?: return
            val curve = Bes.parseEq(own)?.stockCurve ?: return
            prefs.edit().clear().putString(BES_STOCK, own.hex()).apply()
            _stockCurves.value = mapOf(EQPreset.SL_EQ to curve)
            return
        }
        // The cached curves belong to one pair of buds: other buds (or new firmware) may be tuned differently.
        val owner = "${chip.name} ${chip.firmware ?: "?"}"
        if (prefs.getString("owner", null) != owner) {
            prefs.edit().clear().putString("owner", owner).apply()
            _stockCurves.value = emptyMap()
        }
        for (preset in availablePresets(buds.value)) {
            repeat(2) {
                if (_stockCurves.value.containsKey(preset) || !buds.value.isReady) return@repeat
                runCatching { readStockCurve(preset) }
            }
        }
    }

    /** Reads one factory tuning (read only) and keeps it for the profile shown. */
    private suspend fun readStockCurve(preset: EQPreset) {
        val profile = _currentProfileID.value
        val data = session.readStockCurveData(preset)
        val curve = StockCurve.parse(data) ?: throw BudsError.Rejected
        if (_currentProfileID.value != profile) throw BudsError.NotConnected // another profile was opened meanwhile
        _stockCurves.value += preset to curve
        prefs.edit().putString(preset.name, data.hex()).apply()
    }

    /** The transparency level slider (Settings): on earbuds whose firmware has it (AB1571, Max V3 TB). */
    fun showsTransparencyLevel(s: BudsState): Boolean = canWrite(s) && s.supportsTransparencyGain

    /** The level these earbuds report, or while transparency is off the one FlyEQ will set again. */
    fun transparencyLevel(s: BudsState): Int? =
        if (s.forgetsTransparencyGain && s.noiseControl != NoiseControl.TRANSPARENCY && s.transparencyGain != null) {
            store.transparencyLevel ?: s.transparencyGain
        } else s.transparencyGain

    /** Picked while another level was being written; sent right after it. */
    private var queuedTransparency: Int? = null
    /** Levels in a row that could not be set again: after a few FlyEQ stops asking until the next connection. */
    private var failedRestores = 0

    /**
     * The Max V3 TB forgets the level in the case: whenever its settings were read and transparency plays, the level is
     * checked and set again if needed. Quiet when it fails; the next read of the settings tries again.
     */
    private fun keepTransparencyLevel() {
        val s = buds.value
        if (onlyReads || !canWrite(s) || !s.forgetsTransparencyGain || s.noiseControl != NoiseControl.TRANSPARENCY) return
        if (_pendingTransparency.value != null || failedRestores >= 3) return
        val kept = store.transparencyLevel ?: return
        _pendingTransparency.value = kept
        viewModelScope.launch {
            try {
                // Just switched to: let the mode start first.
                kotlinx.coroutines.delay(700)
                val reads = session.readTransparencyGain()
                val now = buds.value
                if (canWrite(now) && queuedTransparency == null) {
                    TransparencyGain.toRestore(kept, reads, now.noiseControl)?.let {
                        session.setTransparencyGain(it)
                        failedRestores = 0
                    }
                }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Exception) {
                // Switched to another mode meanwhile is no failure.
                if (buds.value.noiseControl == NoiseControl.TRANSPARENCY) failedRestores += 1
            } finally {
                transparencyWritten()
            }
        }
    }

    private fun transparencyWritten() {
        _pendingTransparency.value = null
        queuedTransparency?.let { queuedTransparency = null; setTransparencyGain(it) }
    }

    fun setTransparencyGain(centi: Int) {
        // Only in transparency: the buds apply the gain to the mode that plays.
        if (!canWrite(buds.value) || buds.value.noiseControl != NoiseControl.TRANSPARENCY) return
        if (_pendingTransparency.value != null) {
            // The slider stays usable while one level is written: the latest pick follows right after.
            queuedTransparency = centi
            _pendingTransparency.value = centi
            return
        }
        if (centi == buds.value.transparencyGain) return
        _pendingTransparency.value = centi
        val store = store // the profile it was chosen for
        viewModelScope.launch {
            try {
                session.setTransparencyGain(centi)
                if (buds.value.forgetsTransparencyGain) {
                    store.transparencyLevel = centi.takeIf { it != 0 }
                    failedRestores = 0
                }
                _error.value = null
            } catch (e: Exception) {
                report(e)
                session.readTransparencyGain()
            } finally {
                transparencyWritten()
            }
        }
    }

    /** For the battery pop-up: transparency on and its level read. False when the earbuds did not follow. */
    suspend fun switchToTransparency(): Boolean {
        setNoise(NoiseControl.TRANSPARENCY)
        return kotlinx.coroutines.withTimeoutOrNull(8_000) {
            awaitIdle()
            buds.first { it.noiseControl == NoiseControl.TRANSPARENCY }
            kotlinx.coroutines.withTimeoutOrNull(2_000) { buds.first { it.transparencyGain != null } }
            _pendingTransparency.first { it == null }
        } != null || buds.value.noiseControl == NoiseControl.TRANSPARENCY
    }

    /**
     * For the battery pop-up. True without a change when another mode plays meanwhile (the card then shows that mode);
     * false when the earbuds did not take the level.
     */
    suspend fun changeTransparencyLevel(centi: Int): Boolean {
        kotlinx.coroutines.withTimeoutOrNull(2_000) { buds.first { it.transparencyGain != null } }
        if (buds.value.noiseControl != NoiseControl.TRANSPARENCY) return true
        setTransparencyGain(centi)
        kotlinx.coroutines.withTimeoutOrNull(8_000) { _pendingTransparency.first { it == null } }
        return buds.value.transparencyGain == centi || buds.value.noiseControl != NoiseControl.TRANSPARENCY
    }

    private fun loadStock(): Map<EQPreset, StockCurve> {
        prefs.getString(BES_STOCK, null)?.let(::hexBytes)?.let(Bes::parseEq)?.let { return mapOf(EQPreset.SL_EQ to it.stockCurve) }
        return EQPreset.entries.mapNotNull { p ->
            prefs.getString(p.name, null)?.let(::hexBytes)?.let(StockCurve::parse)?.let { p to it }
        }.toMap()
    }

    /** A further setting can be changed: buds writable and the command approved (tested with the CLI). */
    fun optionWritable(option: BudsOption, state: BudsState): Boolean =
        if (state.isBES) canWrite(state) && when (option) {
            BudsOption.WEAR_DETECTION -> Bes.Setting.WEAR_DETECTION in state.besWritable
            BudsOption.GAME_MODE -> Bes.Setting.GAME_MODE in state.besWritable
            else -> false
        } else canWrite(state) && OutgoingGuard.isApproved(option) && optionShown(option)

    /** The picked model's settings as Flycc shows them (no stem or head-tracking settings on the Max V3 TB). */
    fun optionShown(option: BudsOption): Boolean = CloneModels.model(myModel())?.options?.contains(option) ?: true

    /** The noise modes the picked model has (the Max V3 TB has no adaptive mode). */
    fun noiseModes(): List<NoiseControl> = CloneModels.model(myModel())?.noiseModes ?: NoiseControl.entries

    /** The picked model has its live EQ confirmed (`CloneModel.liveEQ`); the session lets custom EQs through then. */
    fun modelHasLiveEQ(): Boolean = CloneModels.model(myModel())?.liveEQ == true

    fun setOption(option: BudsOption, value: Int) {
        if (!canWrite(buds.value)) return
        val write = OptionWrite(option, value)
        if (_pendingOption.value != null) {
            // The controls stay usable while one setting is written: the latest pick follows right after.
            queuedOption = write
            _pendingOption.value = _pendingOption.value?.copy() // recompose with the queued value
            return
        }
        if (buds.value.settings?.value(option) == value) return
        _pendingOption.value = write
        viewModelScope.launch {
            try {
                session.setOption(option, value)
                _error.value = null
                _savedOption.value = option
                savedJob?.cancel()
                savedJob = viewModelScope.launch { delay(1_500); _savedOption.value = null }
            } catch (e: Exception) {
                report(e)
            } finally {
                _pendingOption.value = null
                queuedOption?.let { queuedOption = null; setOption(it.option, it.value) }
            }
        }
    }

    // ---- Device profiles: recognising, adding, switching

    init {
        // Nothing is written unless the connected earbuds are recognised and shown (widget and tile included).
        session.writesAllowed = { _showsConnected.value && !onlyReads }
        viewModelScope.launch {
            combine(connectedBuds, _connectedProfileID, _newEarbuds) { s, id, new -> Triple(s, id, new) }.collect { (s, id, new) ->
                when {
                    !s.isReady || (id == null && new == null) -> Unit // not known yet whose they are
                    s.batteryCurrent && s.settingsCurrent -> readingsProfile = id
                    // Half read: the other half may still be the previous earbuds'.
                    (s.batteryCurrent || s.settingsCurrent) && id != readingsProfile -> readingsProfile = null
                }
            }
        }
        // Once the earbuds answered (chip read, or found unreadable): whose are they? Gone: forget which profile.
        viewModelScope.launch {
            connectedBuds.map { it.isReady && !it.isSilent && (it.chip != null || it.chipUnknown) }.distinctUntilChanged().collect { known ->
                if (known) resolveProfile() else if (!connectedBuds.value.isReady) earbudsGone()
            }
        }
    }

    /** The link's id of the connected earbuds: their Bluetooth address; demo mode has none, the name stands in. */
    private fun linkID(name: String): String? =
        if (link == null) "name:$name" else link.connectedAddress?.let { "bt:" + it.lowercase() }

    private fun resolveProfile() {
        val s = connectedBuds.value
        val name = (link?.state?.value as? SppLink.State.Ready)?.name ?: if (link == null) DemoMode.name else return
        // A real link always has an address when it is ready; without one nothing is recognised.
        val linkID = linkID(name) ?: return
        val chip = s.chip?.name
        when (val match = ProfileMatch.find(linkID, name, chip, _profiles.value)) {
            is ProfileMatch.Known, is ProfileMatch.Adopt -> {
                val id = if (match is ProfileMatch.Known) match.id else (match as ProfileMatch.Adopt).id
                updateProfile(id) { p ->
                    // The profile from older data ("My Earbuds") takes the earbuds' name when they claim it.
                    val named = if (p.nameIsAuto || p.isUnclaimed) p.copy(name = name, nameIsAuto = true) else p
                    named.copy(
                        linkIDs = if (linkID in p.linkIDs) p.linkIDs else p.linkIDs + linkID,
                        bluetoothName = name, chip = chip ?: p.chip, firmware = s.chip?.firmware ?: p.firmware,
                        lastSeen = System.currentTimeMillis(),
                    )
                }
                _connectedProfileID.value = id
                _newEarbuds.value = null
                if (_currentProfileID.value == id) { updateShown(); return }
                if (isBusyWithEarbuds()) { _switchOffer.value = id; updateShown(); return }
                switchProfile(id)
            }
            is ProfileMatch.Ask, ProfileMatch.New -> {
                _connectedProfileID.value = null
                updateShown()
                val candidates = CloneModels.candidates(chip)
                val new = NewEarbuds(linkID, name, chip, s.chip?.shortName,
                    DemoMode.model?.let(CloneModels::model) ?: detectedModel() ?: candidates.singleOrNull(), suggestion = null)
                // Earbuds the phone forgot and paired again get a new address only rarely on Android, but a pair
                // with the same name is suggested all the same; only one it may be assigned to, so "Yes" works.
                val fitting = profilesFor(new)
                val suggestion = (match as? ProfileMatch.Ask)?.id?.takeIf { id -> fitting.any { it.id == id } } ?: fitting.firstOrNull()?.id
                // The test of adding earbuds always shows the sheet for new ones.
                _newEarbuds.value = new.copy(suggestion = suggestion.takeIf { DemoMode.signals == null })
            }
        }
    }

    /** The connected earbuds' features, so their profile shows the same controls offline. */
    private fun rememberCapabilities() {
        val id = _connectedProfileID.value ?: return
        if (!_showsConnected.value) return
        val s = buds.value
        updateProfile(id) {
            it.copy(presetCount = availablePresets(s).size, hasSlots = s.customSlots != null,
                detectedModel = detectedModel()?.id, reportedColor = reportedColor(s)?.id ?: it.reportedColor, lastSeen = System.currentTimeMillis())
        }
    }

    private fun earbudsGone() {
        bassFix.disconnected()
        _connectedProfileID.value = null
        _newEarbuds.value = null
        _switchOffer.value = null
        updateShown()
    }

    /** A slot write, a preview or the hearing test runs for the profile shown: no switching until it is done. */
    fun isBusyWithEarbuds(): Boolean = _pendingSlot.value != null || preview != null || hearingSuspended ||
        _isWritingColor.value || bassFix.state.value.isWriting

    /** The profiles [new] may be assigned to: same chip, same model when both are known; likeliest first. */
    fun profilesFor(new: NewEarbuds): List<DeviceProfile> {
        val models = _profiles.value.mapNotNull { p ->
            val picked = cloneModelKey(p.chip)?.let { ui.getString("cloneModel.$it@${p.id}", null) }?.takeIf { CloneModels.model(it) != null }
            (picked ?: p.detectedModel)?.let { p.id to it }
        }.toMap()
        return ProfileMatch.candidates(new.bluetoothName, new.chip, new.model?.id, _profiles.value, models)
    }

    /** The name the card suggests, with a number when a profile has it already ("Pro 3", "Pro 3 (2)"). */
    fun suggestedName(new: NewEarbuds): String {
        val base = new.model?.name ?: new.bluetoothName
        val taken = _profiles.value.map { it.name }.toSet()
        if (base !in taken) return base
        return (2..99).map { "$base ($it)" }.firstOrNull { it !in taken } ?: base
    }

    /** Whether the sheet for new earbuds was closed before: "Not Now" is not asked again at every connection. */
    fun wasWelcomed(new: NewEarbuds): Boolean = new.linkID in ui.getStringSet("welcomed", emptySet()).orEmpty()
    fun setWelcomed(new: NewEarbuds) = ui.edit().putStringSet("welcomed", ui.getStringSet("welcomed", emptySet()).orEmpty() + new.linkID).apply()

    fun addNewEarbuds(name: String) {
        val new = _newEarbuds.value ?: return
        val trimmed = name.trim().take(40)
        val profile = DeviceProfile(
            name = trimmed.ifEmpty { new.bluetoothName }, nameIsAuto = trimmed.isEmpty() || trimmed == new.bluetoothName,
            linkIDs = listOf(new.linkID), bluetoothName = new.bluetoothName, chip = new.chip,
            firmware = connectedBuds.value.chip?.firmware, lastSeen = System.currentTimeMillis(),
        )
        setProfiles(_profiles.value + profile)
        _newEarbuds.value = null
        _connectedProfileID.value = profile.id
        switchProfile(profile.id)
    }

    /** The new earbuds are ones a profile already has (e.g. after pairing them again): they open that profile. */
    fun assignNewEarbuds(id: String) {
        val new = _newEarbuds.value ?: return
        // Never onto a profile of another chip or model (a Max profile on in-ears).
        if (profilesFor(new).none { it.id == id }) return
        updateProfile(id) {
            it.copy(linkIDs = if (new.linkID in it.linkIDs) it.linkIDs else it.linkIDs + new.linkID,
                bluetoothName = new.bluetoothName, chip = new.chip ?: it.chip, lastSeen = System.currentTimeMillis())
        }
        _newEarbuds.value = null
        _connectedProfileID.value = id
        switchProfile(id)
    }

    /** Shows another profile. Nothing is sent: its earbuds get their EQ when they connect. */
    fun switchProfile(id: String) {
        if (_profiles.value.none { it.id == id }) return
        if (isBusyWithEarbuds() && id != _currentProfileID.value) return
        if (id != _currentProfileID.value && _undo.value != null) {
            // The undo ends with the switch. Freeing a deleted EQ's slot comes first, while its earbuds are shown.
            dismissUndo()
            if (isBusyWithEarbuds()) return whenIdle { switchProfile(id) }
        }
        _switchOffer.value = null
        val changed = _currentProfileID.value != id
        if (changed) discardUntouchedDrafts()
        _currentProfileID.value = id
        profileStore.currentID = id
        if (changed) loadProfileData()
        // Back on the connected earbuds: the readers above run again (factory tunings, active EQ, slots).
        updateShown()
    }

    fun renameProfile(id: String, name: String) {
        val trimmed = name.trim().take(40)
        if (trimmed.isEmpty()) return
        updateProfile(id) { it.copy(name = trimmed, nameIsAuto = false) }
    }

    /** The profile of connected earbuds stays (it would come back as new earbuds at once). */
    fun canDeleteProfile(id: String): Boolean = id != _connectedProfileID.value

    fun deleteProfile(id: String) {
        // While a test or preview runs the shown profile stays: nothing could be shown in its place.
        if (!canDeleteProfile(id) || (_currentProfileID.value == id && isBusyWithEarbuds())) return
        if (_currentProfileID.value == id) dismissUndo()
        setProfiles(_profiles.value.filter { it.id != id })
        profileStore.removeData(id)
        batteryLog.remove("profile:$id")
        if (_currentProfileID.value != id) return
        val next = _connectedProfileID.value ?: _profiles.value.firstOrNull()?.id
        if (next != null) switchProfile(next) else {
            _currentProfileID.value = null
            profileStore.currentID = null
            loadProfileData()
            updateShown()
        }
    }

    private fun setProfiles(list: List<DeviceProfile>) {
        _profiles.value = list
        profileStore.save(list)
    }

    private fun updateProfile(id: String, change: (DeviceProfile) -> DeviceProfile) {
        val list = _profiles.value
        val i = list.indexOfFirst { it.id == id }.takeIf { it >= 0 } ?: return
        val p = change(list[i])
        if (p != list[i]) setProfiles(list.toMutableList().also { it[i] = p })
    }

    /** Puts the shown profile's EQs, tuning, factory tunings and model choice in place. Sends nothing. */
    private fun loadProfileData() {
        val id = _currentProfileID.value
        store = CustomEQStore(app, isDemo, id ?: "none")
        prefs = profileStore.stockPrefs(id)
        queuedCurve = null
        _customEQs.value = store.load()
        _activeCustomID.value = store.activeID?.takeIf { a -> _customEQs.value.any { it.id == a } }
        _hearing.value = store.hearing
        _cleanBass.value = store.cleanBass
        _musicLimit.value = store.musicLimit
        _bassFixSuggested.value = store.bassFixSuggested
        _stockCurves.value = loadStock()
        _cloneModels.value = loadCloneModels()
        currentProfile()?.let { batteryLog.use("profile:${it.id}", it.bluetoothName) }
    }

    private fun report(e: Throwable) {
        if (e is BudsError.Blocked && e.reason == NOT_RECOGNISED) return
        _error.value = message(e)
    }

    fun message(e: Throwable): String {
        val c = getApplication<Application>()
        return when (e) {
            is BudsError.NotConnected -> c.getString(R.string.error_not_connected)
            is BudsError.Timeout -> c.getString(R.string.error_timeout)
            is BudsError.Rejected -> c.getString(R.string.error_rejected)
            is BudsError.VerificationFailed -> c.getString(R.string.error_not_applied)
            is BudsError.Blocked -> c.getString(R.string.error_blocked, e.reason)
            is BudsError.UnverifiedChip -> c.getString(R.string.error_unverified_chip, e.chip)
            is PEQError.Invalid -> c.getString(R.string.error_eq_invalid, e.message)
            is PEQError.LibraryRefused -> c.getString(R.string.error_eq_library)
            else -> e.message ?: e.toString()
        }
    }


    init {
        // Last in the class: every flow it reads is initialised by now.
        io.github.janhurn9400.flyeq.widget.WidgetState.observe(this, app, viewModelScope)
    }

    companion object {
        const val UNDO_MILLIS = 10_000L
        private const val IDLE_TIMEOUT = 20_000L
        const val MAX_NAME_LENGTH = 40
        const val MAX_EQS = 30
        private const val BES_PREFS = "besEQ"
        private const val BES_STOCK = "bes"

        fun canWrite(s: BudsState) = s.isReady && s.writeAccess != WriteAccess.READ_ONLY && !s.exclusive

        /** The factory presets the buds have: all five on verified chips, else as many as their settings announce. */
        const val NOT_RECOGNISED = "earbuds not recognised yet"

        fun availablePresets(s: BudsState): List<EQPreset> =
            if (s.chip?.isVerified == true) EQPreset.entries
            else EQPreset.entries.take(s.eqPresetCount ?: s.offlinePresetCount ?: EQPreset.entries.size)
    }
}

/** Debug builds: `adb shell am start -n io.github.janhurn9400.flyeq.debug/io.github.janhurn9400.flyeq.MainActivity --ez demo true`. */
/** Debug (`--ez demoHR true`): what simulated HR buds answer to `AT+CB` (serial line on purpose, it must be dropped). */
private const val DEMO_HR_ANSWER = "CB=03E,1\r\nCA=Pro 2 HR (Demo)\r\nCC=80,75,40\r\nCE=1\r\nSN=DEMO123\r\nVER=1.4.2\r\nOK\r\n"

object DemoMode {
    var enabled = false
    /** Debug: demo buds that look like an HR build (Airoha 1562, no Flycc settings) and answer the HR check. */
    var hr = false
    /** Debug: simulated Huilian earbuds in the report for unknown earbuds (no Bluetooth involved). */
    var huilian = false
    /** Debug: the simulated buds' name; for screenshots also hides the "Demo" badge when set (`--es demoName …`). */
    var name = "Demo-Buds"
    var screenshots = false
    /** Debug: the demo buds answer nothing (`--ez demoSilent true`), to see the "no answer" hint. */
    var silent = false
    /** Debug: so many reads of the bass fix data the simulated Max's second cup leaves unanswered (`--ei demoLost 1`). */
    var lostReads = 0
    /** Debug: the demo buds are Max V3 TB headphones (`--ez demoMax true`). */
    var max = false
    /** Debug: the model new demo earbuds are taken for (`--es demoModel tb-pro3-v7`), and what their signal check hears (`--es demoSignals opens|connects|nothing`). */
    var model: String? = null
    var signals: String? = null
    /** Debug: BES2600 earbuds (`--ez demoBES true`); `demoBESForeign`: they hold an EQ from another app. */
    var bes = false
    var besForeign = false
}

/** Debug (`--ez demoMax true`): the simulated buds are Max V3 TB headphones (shared/fixtures/stock-presets-ab1562e.json). */
private object DemoMax {
    private fun file(app: Application, cup: Int) = java.io.File(app.filesDir, "demo-e106-$cup")
    private fun kept(app: Application, cup: Int) = runCatching { file(app, cup).readBytes() }.getOrNull()

    /** What was written stays over a start of the app, as on real headphones. */
    fun keep(buds: DemoBuds, app: Application) {
        for (cup in 0..1) buds.value(MusicLimiter.NVKEY, cup)?.let { file(app, cup).writeBytes(it) }
    }

    fun apply(buds: DemoBuds, app: Application) {
        val o = runCatching { app.assets.open("stock-presets-ab1562e.json").use { org.json.JSONObject(it.reader().readText()) } }.getOrNull() ?: return
        buds.chipName = "AB1562E"
        buds.firmware = "V151.1.25.1"
        val keys = o.getJSONObject("nvkeys")
        // The music limiter as we know it: on, -5 dB (docs/max-v3-bass.md).
        val limiter = ByteArray(MusicLimiter.LENGTH).also { b ->
            b[0] = 1
            val level = (134_217_728 * Math.pow(10.0, -5.0 / 20)).toInt()
            for (at in listOf(0x44, 0x50)) for (i in 0 until 4) b[at + i] = (level shr (8 * i)).toByte()
        }
        // The write path needs real data (known by checksum, not in the repo): a file pushed to the app's folder on an
        // emulator stands in for it. There is no Bluetooth in demo mode.
        val real = runCatching { hexBytes(java.io.File(app.getExternalFilesDir(null), "e106.txt").readText().filter(Char::isLetterOrDigit)) }.getOrNull()
        buds.targets = hexBytes("0000020805070305")
        for (cup in 0..1) buds.store(MusicLimiter.NVKEY, kept(app, cup) ?: real ?: limiter, cup)
        buds.nvkeys = keys.keys().asSequence().associate { it.removePrefix("0x").toInt(16) to hexBytes(keys.getString(it))!! }
        buds.settings = hexBytes(o.getString("settings"))!!.also { if (it.size > HeadsetColor.SETTING) it[HeadsetColor.SETTING] = 6 }
        buds.info = buds.info.copyOf().also { it[1] = 0x81.toByte(); it[7] = 0x5B }
        buds.losesLimiter[1] = DemoMode.lostReads
    }
}

/** Key for the model choice: the chip family ("AB1562AE" from "AB1562AE_Earbuds"), or null without a chip name. */
fun cloneModelKey(chipName: String?): String? = chipName?.substringBefore('_')?.uppercase()?.takeIf { it.isNotEmpty() }
