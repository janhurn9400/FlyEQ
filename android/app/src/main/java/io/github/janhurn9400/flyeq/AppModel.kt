package io.github.janhurn9400.flyeq

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import io.github.janhurn9400.flyeq.bt.SppLink
import io.github.janhurn9400.flyeq.race.BudsError
import io.github.janhurn9400.flyeq.race.BudsOption
import io.github.janhurn9400.flyeq.race.BudsSession
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.DemoBuds
import io.github.janhurn9400.flyeq.race.PEQBand
import io.github.janhurn9400.flyeq.race.PEQFit
import io.github.janhurn9400.flyeq.race.DemoStock
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.StockCurve
import io.github.janhurn9400.flyeq.race.hex
import io.github.janhurn9400.flyeq.race.hexBytes
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.OutgoingGuard
import io.github.janhurn9400.flyeq.race.PEQError
import io.github.janhurn9400.flyeq.race.WriteAccess
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.Dispatchers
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

/** Owns the Bluetooth link and the session; UI actions go through here. Mirror of FlyEQ/Sources/AppModel.swift. */
class AppModel(app: Application) : AndroidViewModel(app) {
    val isDemo: Boolean = DemoMode.enabled
    private val link: SppLink? = if (isDemo) null else SppLink(app, viewModelScope)
    private val demo: DemoBuds? = if (isDemo) DemoBuds(viewModelScope, nvkeys = DemoStock.nvkeys) else null
    val session = BudsSession(link ?: demo!!, viewModelScope)

    val buds: StateFlow<BudsState> = session.state
    val log = session.log

    val connection: StateFlow<Connection> =
        (link?.state ?: MutableStateFlow(SppLink.State.Ready("Demo-Buds"))).combine(session.state) { l, s ->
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
    private val _pendingOption = MutableStateFlow<BudsOption?>(null)
    val pendingOption: StateFlow<BudsOption?> = _pendingOption.asStateFlow()

    private val _pendingEQ = MutableStateFlow<EQPreset?>(null)
    val pendingEQ: StateFlow<EQPreset?> = _pendingEQ.asStateFlow()

    /** Factory tuning per preset (NVKEY `0xE410 + n`, read only), cached for one pair of buds and firmware. */
    private val prefs = app.getSharedPreferences("stock", 0)
    private val _stockCurves = MutableStateFlow(loadStock())
    val stockCurves: StateFlow<Map<EQPreset, StockCurve>> = _stockCurves.asStateFlow()

    /** One message at a time, shown as a snackbar. */
    private val _error = MutableStateFlow<String?>(null)
    val error: StateFlow<String?> = _error.asStateFlow()

    init {
        // Once per connection, after the chip is known: read the factory curves the app does not have yet.
        viewModelScope.launch {
            buds.map { it.isReady && it.chip != null }.distinctUntilChanged().filter { it }.collect {
                readStockCurves()
                // The buds keep a custom curve in RAM only: send the active one again.
                activeCustomID.value?.let(::customEQ)?.let(::send)
            }
        }
    }

    fun start() {
        link?.start()
    }

    fun permissionGranted() {
        link?.retry()
    }

    fun dismissError() {
        _error.value = null
    }

    fun refresh() {
        viewModelScope.launch { runCatching { session.refresh() }.onFailure { report(it) } }
    }

    fun setNoise(value: NoiseControl) {
        if (_pendingNoise.value != null || value == buds.value.noiseControl) return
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

    fun setEQ(value: EQPreset) {
        val s = buds.value
        if (_pendingEQ.value != null || (value == s.eqPreset && s.customEQ == null && _activeCustomID.value == null)) return
        _pendingEQ.value = value
        viewModelScope.launch {
            try {
                // A custom curve still on its way would land after the preset and override it: drop the queued one
                // and let the one in flight finish first.
                queuedCurve = null
                sendJob?.join()
                session.setEQPreset(value)
                setActive(null)
                _error.value = null
            } catch (e: Exception) {
                report(e)
            } finally {
                _pendingEQ.value = null
            }
        }
    }

    // ---- Custom EQ

    private val store = CustomEQStore(app, isDemo)
    private val _customEQs = MutableStateFlow(store.load())
    val customEQs: StateFlow<List<CustomEQ>> = _customEQs.asStateFlow()

    /** The user's choice: a custom curve (null = Flycc preset). Re-sent on every connect (the buds keep it in RAM only). */
    private val _activeCustomID = MutableStateFlow(store.activeID?.takeIf { id -> _customEQs.value.any { it.id == id } })
    val activeCustomID: StateFlow<String?> = _activeCustomID.asStateFlow()
    private val _isSendingCustom = MutableStateFlow(false)
    val isSendingCustom: StateFlow<Boolean> = _isSendingCustom.asStateFlow()
    private var queuedCurve: CustomEQ? = null
    private var sendJob: Job? = null
    private var lastFit: List<PEQBand>? = null

    fun customEQ(id: String): CustomEQ? = _customEQs.value.firstOrNull { it.id == id }

    private fun setList(list: List<CustomEQ>) {
        _customEQs.value = list
        store.save(list)
    }

    private fun setActive(id: String?) {
        _activeCustomID.value = id
        store.activeID = id
    }

    /** Makes a custom curve the active EQ and sends it. */
    fun applyCustom(id: String) {
        val eq = customEQ(id) ?: return
        if (_pendingEQ.value != null) return
        setActive(id)
        send(eq)
    }

    /** Stores an edited curve; sends it right away when it is the active one (coalesced while dragging). */
    fun updateCustom(eq: CustomEQ) {
        val clean = eq.sanitized
        val list = _customEQs.value
        val i = list.indexOfFirst { it.id == clean.id }.takeIf { it >= 0 } ?: return
        setList(list.toMutableList().also { it[i] = clean })
        if (_activeCustomID.value == clean.id) send(clean)
    }

    /** A new flat EQ on top of what plays now (the active custom EQ's base, else the preset the buds report). */
    fun newCustom(): String {
        val c = getApplication<Application>()
        var n = _customEQs.value.size + 1
        while (_customEQs.value.any { it.name == c.getString(R.string.my_eq, n) }) n++
        val base = _activeCustomID.value?.let(::customEQ)?.base ?: buds.value.eqPreset ?: EQPreset.SL_EQ
        val eq = CustomEQ.new(c.getString(R.string.my_eq, n), base)
        setList(_customEQs.value + eq)
        return eq.id
    }

    fun renameCustom(id: String, name: String) {
        val trimmed = name.take(MAX_NAME_LENGTH)
        setList(_customEQs.value.map { if (it.id == id) it.copy(name = trimmed) else it })
    }

    fun duplicateCustom(id: String) {
        val eq = customEQ(id) ?: return
        val copy = CustomEQ(name = getApplication<Application>().getString(R.string.eq_copy, eq.name), bands = eq.bands,
            mode = eq.mode, tone = eq.tone, base = eq.base, theme = eq.theme)
        setList(_customEQs.value + copy)
    }

    /** Deletes a curve; undoable for a while. If it was playing, the buds go back to the preset they report. */
    fun deleteCustom(id: String) {
        val list = _customEQs.value
        val index = list.indexOfFirst { it.id == id }.takeIf { it >= 0 } ?: return
        val eq = list[index]
        val playing = _activeCustomID.value == id
        setList(list - eq)
        if (playing) {
            if (canWrite(buds.value)) setEQ(buds.value.eqPreset ?: EQPreset.SL_EQ) else setActive(null)
        }
        offerUndo(getApplication<Application>().getString(R.string.eq_deleted, eq.name)) {
            if (_customEQs.value.any { it.id == id }) return@offerUndo
            setList(_customEQs.value.toMutableList().also { it.add(minOf(index, it.size), eq) })
            if (playing) applyCustom(id)
        }
    }

    /** Sends the newest curve; while one is in flight only the latest waiting curve is kept. */
    private fun send(eq: CustomEQ) {
        if (!canWrite(buds.value)) return // re-sent on connect
        queuedCurve = eq
        if (sendJob?.isActive == true) return
        _isSendingCustom.value = true
        sendJob = viewModelScope.launch {
            while (true) {
                val next = queuedCurve ?: break
                queuedCurve = null
                val base = next.base?.let { _stockCurves.value[it] }
                if (next.base != null && base == null) {
                    _error.value = getApplication<Application>().getString(
                        if (buds.value.chip?.isVerified == true) R.string.error_stock_pending else R.string.error_stock_unknown)
                }
                val warm = lastFit
                val (bands, master) = withContext(Dispatchers.Default) {
                    val b = base?.let { PEQFit.tuned(it, next.bands, warm) } ?: next.bands
                    b to PEQFit.levelMatchedMaster(b, PEQFit.targetDB(base, next.bands))
                }
                if (base != null) lastFit = bands
                try {
                    try {
                        session.setCustomEQ(bands, master)
                    } catch (_: BudsError.Timeout) {
                        delay(400) // one retry: a single missed answer should not show an error
                        session.setCustomEQ(bands, master)
                    }
                    if (base != null || next.base == null) _error.value = null
                } catch (e: Exception) {
                    report(e)
                }
            }
            _isSendingCustom.value = false
        }
    }

    // ---- Undo

    /** The last destructive action, undoable for [UNDO_MILLIS]. Only one at a time: a new one finalises the previous. */
    class UndoOffer(val title: String, val until: Long, val undo: () -> Unit, val commit: (() -> Unit)?)

    private val _undo = MutableStateFlow<UndoOffer?>(null)
    val undoOffer: StateFlow<UndoOffer?> = _undo.asStateFlow()

    fun offerUndo(title: String, commit: (() -> Unit)? = null, undo: () -> Unit) {
        _undo.value?.commit?.invoke()
        val offer = UndoOffer(title, System.currentTimeMillis() + UNDO_MILLIS, undo, commit)
        _undo.value = offer
        viewModelScope.launch {
            delay(UNDO_MILLIS)
            if (_undo.value === offer) {
                _undo.value = null
                offer.commit?.invoke()
            }
        }
    }

    fun performUndo() {
        val offer = _undo.value ?: return
        _undo.value = null
        offer.undo()
    }

    fun dismissUndo() {
        val offer = _undo.value ?: return
        _undo.value = null
        offer.commit?.invoke()
    }

    /** Flycc's names are only known for tested chips; other chips get neutral numbers. */
    fun presetName(preset: EQPreset, state: BudsState): String =
        if (state.chip?.isVerified == true) preset.displayName
        else getApplication<Application>().getString(io.github.janhurn9400.flyeq.R.string.preset_number, preset.raw + 1)

    private suspend fun readStockCurves() {
        val chip = buds.value.chip ?: return
        if (!chip.isVerified) return // NVKEY layout only known for AB157x
        // The cached curves belong to one pair of buds: other buds (or new firmware) may be tuned differently.
        val owner = "${chip.name} ${chip.firmware ?: "?"}"
        if (prefs.getString("owner", null) != owner) {
            prefs.edit().clear().putString("owner", owner).apply()
            _stockCurves.value = emptyMap()
        }
        for (preset in EQPreset.entries) {
            repeat(2) {
                if (_stockCurves.value.containsKey(preset) || !buds.value.isReady) return@repeat
                val data = runCatching { session.readNVKey(StockCurve.NVKEY_BASE + preset.raw) }.getOrNull() ?: return@repeat
                val curve = StockCurve.parse(data) ?: return@repeat
                _stockCurves.value += preset to curve
                prefs.edit().putString(preset.name, data.hex()).apply()
            }
        }
    }

    private fun loadStock(): Map<EQPreset, StockCurve> = EQPreset.entries.mapNotNull { p ->
        prefs.getString(p.name, null)?.let(::hexBytes)?.let(StockCurve::parse)?.let { p to it }
    }.toMap()

    /** A further setting can be changed: buds writable and the command approved (tested with the CLI). */
    fun optionWritable(option: BudsOption, state: BudsState): Boolean =
        canWrite(state) && OutgoingGuard.isApproved(option)

    fun setOption(option: BudsOption, value: Int) {
        if (_pendingOption.value != null || buds.value.settings?.value(option) == value) return
        _pendingOption.value = option
        viewModelScope.launch {
            try {
                session.setOption(option, value)
                _error.value = null
            } catch (e: Exception) {
                report(e)
            } finally {
                _pendingOption.value = null
            }
        }
    }

    private fun report(e: Throwable) {
        _error.value = message(e)
    }

    private fun message(e: Throwable): String {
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

    override fun onCleared() {
        link?.stop()
    }

    companion object {
        const val UNDO_MILLIS = 30_000L
        const val MAX_NAME_LENGTH = 40
        const val MAX_EQS = 30

        fun canWrite(s: BudsState) = s.isReady && s.writeAccess != WriteAccess.READ_ONLY
    }
}

/** Debug builds: `adb shell am start -n io.github.janhurn9400.flyeq.debug/io.github.janhurn9400.flyeq.MainActivity --ez demo true`. */
object DemoMode {
    var enabled = false
}
