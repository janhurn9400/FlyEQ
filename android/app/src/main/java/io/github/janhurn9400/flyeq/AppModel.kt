package io.github.janhurn9400.flyeq

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import io.github.janhurn9400.flyeq.bt.SppLink
import io.github.janhurn9400.flyeq.race.BudsError
import io.github.janhurn9400.flyeq.race.BudsOption
import io.github.janhurn9400.flyeq.race.BudsSession
import io.github.janhurn9400.flyeq.race.BudsState
import io.github.janhurn9400.flyeq.race.DemoBuds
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
import kotlinx.coroutines.launch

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
            buds.map { it.isReady && it.chip != null }.distinctUntilChanged().filter { it }.collect { readStockCurves() }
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
        if (_pendingEQ.value != null || (value == s.eqPreset && s.customEQ == null)) return
        _pendingEQ.value = value
        viewModelScope.launch {
            try {
                session.setEQPreset(value)
                _error.value = null
            } catch (e: Exception) {
                report(e)
            } finally {
                _pendingEQ.value = null
            }
        }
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
        fun canWrite(s: BudsState) = s.isReady && s.writeAccess != WriteAccess.READ_ONLY
    }
}

/** Debug builds: `adb shell am start -n io.github.janhurn9400.flyeq.debug/io.github.janhurn9400.flyeq.MainActivity --ez demo true`. */
object DemoMode {
    var enabled = false
}
