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
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.OutgoingGuard
import io.github.janhurn9400.flyeq.race.PEQError
import io.github.janhurn9400.flyeq.race.WriteAccess
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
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
    private val demo: DemoBuds? = if (isDemo) DemoBuds(viewModelScope) else null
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

    /** One message at a time, shown as a snackbar. */
    private val _error = MutableStateFlow<String?>(null)
    val error: StateFlow<String?> = _error.asStateFlow()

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
