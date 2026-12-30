package io.github.janhurn9400.flyeq.bt

import android.content.Context
import io.github.janhurn9400.flyeq.race.BesControl
import io.github.janhurn9400.flyeq.race.BesEQ
import io.github.janhurn9400.flyeq.race.RaceTransport
import io.github.janhurn9400.flyeq.race.TransportException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * The link the app uses: Airoha earbuds over RACE ([race]), and while none are found, BES2600 earbuds ([besLink]). One
 * pair at a time; the other side rests meanwhile. Mirror of RaceKit's `BudsLink`.
 */
class BudsLink(
    context: Context,
    scope: CoroutineScope,
    besStored: (String) -> BesEQ.Backup?,
    besStore: (String, BesEQ.Backup) -> Boolean,
) : RaceTransport {
    val race = SppLink(context, scope)
    val besLink = BesLink(context, scope, race::connectedAudio, besStored, besStore)

    private val _state = MutableStateFlow<SppLink.State>(SppLink.State.Idle)
    val state: StateFlow<SppLink.State> = _state.asStateFlow()
    private var listener: RaceTransport.Listener? = null
    private var usesBes = false

    override val isReady: Boolean get() = usesBes || race.isReady
    override val bes: BesControl? get() = if (usesBes) besLink.control else null

    /** Address of the connected headphones (memory only). */
    val connectedAddress: String? get() = if (usesBes) besLink.device?.address else race.connectedAddress

    init {
        race.attach(object : RaceTransport.Listener {
            override fun onReady() { besLink.stop(); listener?.onReady() }
            override fun onData(bytes: ByteArray) { listener?.onData(bytes) }
            override fun onDisconnect() { listener?.onDisconnect() }
        })
        scope.launch { race.state.collect(::raceChanged) }
        besLink.onReady = {
            if (race.isReady) besLink.stop() else {
                usesBes = true
                race.stop()
                val d = besLink.device
                _state.value = SppLink.State.Ready(d?.let(race::displayName) ?: BesControl.CHIP_NAME)
                listener?.onReady()
            }
        }
        besLink.onLost = {
            if (usesBes) {
                val name = (_state.value as? SppLink.State.Ready)?.name ?: BesControl.CHIP_NAME
                usesBes = false
                _state.value = SppLink.State.Disconnected(name)
                listener?.onDisconnect()
                if (wanted) race.start()
            }
        }
    }

    private var wanted = false
    val isStarted: Boolean get() = wanted

    override fun attach(listener: RaceTransport.Listener) { this.listener = listener }

    override fun write(frame: ByteArray) {
        if (usesBes) throw TransportException("blocked: BES2600 earbuds speak no RACE")
        race.write(frame)
    }

    fun start() {
        wanted = true
        if (!usesBes) race.start()
    }

    /** Lets go of the channel, so another app can use it. */
    fun stop() {
        wanted = false
        besLink.stop()
        race.stop()
        _state.value = SppLink.State.Idle
    }

    /** Called after a permission was granted. */
    fun retry() {
        wanted = true
        if (usesBes) return
        besLink.stop() // looks again right away
        race.retry()
        raceChanged(race.state.value)
    }

    private fun raceChanged(s: SppLink.State) {
        if (usesBes) return
        when (s) {
            SppLink.State.Searching, is SppLink.State.Disconnected -> if (wanted) besLink.start()
            is SppLink.State.Connecting -> Unit
            else -> besLink.stop()
        }
        _state.value = s
    }
}
