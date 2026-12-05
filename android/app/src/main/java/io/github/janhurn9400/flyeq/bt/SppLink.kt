package io.github.janhurn9400.flyeq.bt

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothA2dp
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHeadset
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.util.Log
import androidx.core.content.ContextCompat
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.race.OutgoingGuard
import io.github.janhurn9400.flyeq.race.RaceTransport
import io.github.janhurn9400.flyeq.race.TransportException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.selects.onTimeout
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import java.io.IOException
import java.util.UUID

/**
 * RACE over RFCOMM/SPP (Classic), the way Flycc Android talks to the buds (HCI snoop 2026-12-05,
 * docs/protocol.md → "Abgleich mit Flycc Android"). The buds are already paired and connected for audio;
 * the link opens the Airoha SPP service on them. No scanning, no GATT.
 *
 * Service UUID `00000000-0000-0000-0099-AABBCCDDEEFF`: the Airoha SPP UUID that the buds advertise in SDP and
 * sonabud (verified on AB1571AM) connects to.
 *
 * The control channel is exclusive: while Flycc holds it, connecting fails.
 */
@SuppressLint("MissingPermission")
class SppLink(private val context: Context, private val scope: CoroutineScope) : RaceTransport {

    sealed interface State {
        data object Idle : State
        data object NoPermission : State
        data object BluetoothOff : State
        data object Unsupported : State

        /** No paired Airoha buds connected. */
        data object Searching : State
        data class Connecting(val name: String) : State
        data class Ready(val name: String) : State

        /** Lost or refused (e.g. Flycc holds the channel); retrying. */
        data class Disconnected(val name: String) : State
    }

    private val _state = MutableStateFlow<State>(State.Idle)
    val state: StateFlow<State> = _state.asStateFlow()

    private val adapter: BluetoothAdapter? = context.getSystemService(BluetoothManager::class.java)?.adapter
    private var listener: RaceTransport.Listener? = null
    @Volatile private var socket: BluetoothSocket? = null
    private var loop: Job? = null
    private var writer: Job? = null
    private val writes = Channel<ByteArray>(Channel.UNLIMITED)
    private val poke = Channel<Unit>(Channel.CONFLATED)
    private var a2dp: BluetoothProfile? = null
    private var headset: BluetoothProfile? = null

    override val isReady: Boolean get() = socket?.isConnected == true && _state.value is State.Ready

    override fun attach(listener: RaceTransport.Listener) {
        this.listener = listener
    }

    /** Sends one frame. The guard runs here as well as in the session: nothing else reaches the socket. */
    override fun write(frame: ByteArray) {
        val verdict = OutgoingGuard.check(frame)
        if (!verdict.allowed) throw TransportException("blockiert: ${verdict.reason}")
        if (!isReady) throw TransportException("nicht verbunden")
        writes.trySend(frame)
    }

    /**
     * Buds whose link just went down. The profile lists can still name them for a moment; connecting then would page
     * them and pull them back with the phone as central, which the buds drop again about 20 s later (logcat
     * 2026-12-05). Cleared when the buds come back on their own.
     */
    private val linkDown = java.util.Collections.synchronizedSet(mutableSetOf<String>())

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            val device = androidx.core.content.IntentCompat.getParcelableExtra(intent, BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
            when (intent.action) {
                BluetoothDevice.ACTION_ACL_DISCONNECTED -> device?.let { linkDown += it.address }
                BluetoothDevice.ACTION_ACL_CONNECTED -> device?.let { linkDown -= it.address }
            }
            poke.trySend(Unit)
        }
    }

    fun start() {
        if (loop?.isActive == true) {
            poke.trySend(Unit)
            return
        }
        val filter = IntentFilter().apply {
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(BluetoothDevice.ACTION_ACL_CONNECTED)
            addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
            addAction(BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED)
            addAction(BluetoothHeadset.ACTION_CONNECTION_STATE_CHANGED)
        }
        ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_EXPORTED)
        loop = scope.launch { run() }
        writer = scope.launch(Dispatchers.IO) {
            for (frame in writes) {
                val s = socket ?: continue
                try {
                    if (BuildConfig.DEBUG) Log.d(TAG, "→ " + frame.hex())
                    s.outputStream.write(frame)
                    s.outputStream.flush()
                } catch (_: IOException) {
                    runCatching { s.close() } // the read loop notices and reports the loss
                }
            }
        }
    }

    fun stop() {
        val wasOpen = socket != null
        loop?.cancel()
        writer?.cancel()
        loop = null
        runCatching { context.unregisterReceiver(receiver) }
        closeSocket()
        a2dp?.let { adapter?.closeProfileProxy(BluetoothProfile.A2DP, it) }
        headset?.let { adapter?.closeProfileProxy(BluetoothProfile.HEADSET, it) }
        a2dp = null
        headset = null
        _state.value = State.Idle
        // The read loop was cancelled with the rest and cannot report the loss itself.
        if (wasOpen) listener?.onDisconnect()
    }

    /** Called after the permission was granted. */
    fun retry() {
        if (loop?.isActive == true) poke.trySend(Unit) else start()
    }

    private fun hasPermission() =
        ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private suspend fun run() {
        var backoff = 2_000L
        while (scope.isActive) {
            val adapter = adapter ?: run { _state.value = State.Unsupported; return }
            if (!hasPermission()) { _state.value = State.NoPermission; waitForPoke(null); continue }
            if (!adapter.isEnabled) { _state.value = State.BluetoothOff; waitForPoke(null); continue }
            ensureProxies(adapter)

            val candidates = candidates(adapter)
            if (candidates.isEmpty()) {
                if (_state.value !is State.Disconnected) _state.value = State.Searching
                waitForPoke(10_000)
                continue
            }
            var connected: Pair<BluetoothDevice, BluetoothSocket>? = null
            for (device in candidates) {
                val name = displayName(device)
                _state.value = State.Connecting(name)
                val s = withContext(Dispatchers.IO) { open(device) }
                if (s != null) { connected = device to s; break }
            }
            if (connected == null) {
                val last = (_state.value as? State.Connecting)?.name
                _state.value = if (last != null) State.Disconnected(last) else State.Searching
                waitForPoke(backoff)
                backoff = (backoff * 2).coerceAtMost(15_000)
                continue
            }
            backoff = 2_000L
            val (device, s) = connected
            val name = displayName(device)
            socket = s
            _state.value = State.Ready(name)
            listener?.onReady()
            withContext(Dispatchers.IO) { readLoop(s) }
            closeSocket()
            _state.value = State.Disconnected(name)
            listener?.onDisconnect()
            waitForPoke(1_500)
        }
    }

    private fun open(device: BluetoothDevice): BluetoothSocket? {
        // No cancelDiscovery(): it needs BLUETOOTH_SCAN, and FlyEQ never scans.
        val s = try {
            device.createRfcommSocketToServiceRecord(AIROHA_SPP)
        } catch (_: Exception) {
            return null
        }
        return try {
            s.connect() // blocks until connected or refused (SDP has no Airoha service, channel busy, out of range)
            s
        } catch (_: Exception) { // IOException, or SecurityException if a permission is missing: never crash
            runCatching { s.close() }
            null
        }
    }

    private fun readLoop(s: BluetoothSocket) {
        val buffer = ByteArray(4096)
        try {
            val input = s.inputStream
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                if (n > 0) {
                    if (BuildConfig.DEBUG) Log.d(TAG, "← " + buffer.copyOf(n).hex())
                    listener?.onData(buffer.copyOf(n))
                }
            }
        } catch (_: IOException) {
            // closed or out of range
        }
    }

    private fun closeSocket() {
        socket?.let { runCatching { it.close() } }
        socket = null
    }

    /**
     * Buds to try: only devices that are connected for audio right now (A2DP / headset), Airoha ones first.
     * Never paired buds that are not connected: opening the socket would page them and make the phone set up the
     * audio link itself (or take the buds away from another phone or Mac). FlyEQ waits until they connect.
     */
    private fun candidates(adapter: BluetoothAdapter): List<BluetoothDevice> {
        val connected = buildList {
            a2dp?.connectedDevices?.let { addAll(it) }
            headset?.connectedDevices?.let { addAll(it) }
        }.distinctBy { it.address }
        val airoha = adapter.bondedDevices.orEmpty().filter { d -> d.uuids?.any { it.uuid == AIROHA_SPP } == true }
        val up = connected.filter { it.address !in linkDown }
        // Connected Airoha buds, then connected devices whose SDP cache is unknown.
        val connectedAiroha = up.filter { c -> airoha.any { it.address == c.address } }
        val connectedUnknown = up.filter { it.uuids == null }
        return (connectedAiroha + connectedUnknown).distinctBy { it.address }
    }

    private fun ensureProxies(adapter: BluetoothAdapter) {
        val l = object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                if (profile == BluetoothProfile.A2DP) a2dp = proxy else headset = proxy
                poke.trySend(Unit)
            }

            override fun onServiceDisconnected(profile: Int) {
                if (profile == BluetoothProfile.A2DP) a2dp = null else headset = null
            }
        }
        if (a2dp == null) adapter.getProfileProxy(context, l, BluetoothProfile.A2DP)
        if (headset == null) adapter.getProfileProxy(context, l, BluetoothProfile.HEADSET)
    }

    private fun displayName(d: BluetoothDevice): String = runCatching { d.alias ?: d.name }.getOrNull() ?: d.address

    /** Waits for a Bluetooth event (or [timeoutMillis]; null = only an event). */
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    private suspend fun waitForPoke(timeoutMillis: Long?) {
        if (timeoutMillis == null) poke.receive()
        else select {
            poke.onReceive {}
            onTimeout(timeoutMillis) {}
        }
    }

    companion object {
        private const val TAG = "FlyEQ.spp"
        private fun ByteArray.hex() = joinToString(" ") { "%02X".format(it) }
        val AIROHA_SPP: UUID = UUID.fromString("00000000-0000-0000-0099-AABBCCDDEEFF")
    }
}
