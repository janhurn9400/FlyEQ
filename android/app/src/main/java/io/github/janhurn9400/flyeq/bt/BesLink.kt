package io.github.janhurn9400.flyeq.bt

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.race.Bes
import io.github.janhurn9400.flyeq.race.BesChannel
import io.github.janhurn9400.flyeq.race.BesControl
import io.github.janhurn9400.flyeq.race.BesEQ
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.hex
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.util.UUID

/**
 * The app's own connection to BES2600 earbuds (BLE GATT). Mirror of RaceKit's `BESLink`. They connect to the phone as
 * classic headphones; their control service sits on a second, advertising Bluetooth device without its UUID in the
 * advertisement (issue #13), so it has to be looked for by name. FlyEQ only does that while headphones with such a
 * name ([audioDevices]) are connected for audio. Everything sent passes `Bes.Guard` in [BesControl].
 *
 * Runs on the main thread, Bluetooth callbacks included.
 */
@SuppressLint("MissingPermission")
@Suppress("DEPRECATION") // the GATT calls that also exist on Android 12
class BesLink(
    private val context: Context,
    private val scope: CoroutineScope,
    /** Headphones connected for audio right now. */
    private val audioDevices: () -> List<BluetoothDevice>,
    /** The saved EQ of the earbuds with this id, and where to keep it. */
    private val stored: (String) -> BesEQ.Backup?,
    private val store: (String, BesEQ.Backup) -> Boolean,
) {
    var control: BesControl? = null
        private set
    /** The headphones the control connection belongs to. */
    var device: BluetoothDevice? = null
        private set
    var onReady: (() -> Unit)? = null
    var onLost: (() -> Unit)? = null

    /** BES2600 headphones are connected, but FlyEQ may not look for their control channel yet. */
    private val _needsScanPermission = MutableStateFlow(false)
    val needsScanPermission: StateFlow<Boolean> = _needsScanPermission.asStateFlow()

    private val adapter = context.getSystemService(BluetoothManager::class.java)?.adapter
    private var search: Job? = null
    private var session: Session? = null
    /** The control device found last per headphones: tried first, so reopening the app needs no search. */
    private val found = mutableMapOf<String, BluetoothDevice>()

    fun start() {
        if (search?.isActive == true || control != null) return
        search = scope.launch { look() }
    }

    fun stop() {
        search?.cancel()
        search = null
        drop()
    }

    private fun allowed(permission: String) =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    private suspend fun look() {
        var tries = 0
        var last: String? = null
        while (scope.isActive) {
            val target = if (allowed(Manifest.permission.BLUETOOTH_CONNECT) && adapter?.isEnabled == true) {
                audioDevices().firstOrNull(::isBes)
            } else null
            if (target == null) {
                _needsScanPermission.value = false
                last = null
                delay(3_000)
                continue
            }
            if (target.address != last) { last = target.address; tries = 0 }
            if (attempt(target)) return
            // After a minute or so look rarely, to save battery.
            tries++
            delay(if (tries < 5) 10_000 else 60_000)
        }
    }

    private fun isBes(d: BluetoothDevice) = runCatching { d.name }.getOrNull().let(::isBesName)

    private fun isBesName(name: String?): Boolean =
        name != null && NAMES.any { name.startsWith(it, ignoreCase = true) }

    /** One round: the device known from before, else the closest one found by a search. True once connected. */
    private suspend fun attempt(audio: BluetoothDevice): Boolean {
        found[audio.address]?.let { if (connect(it, audio)) return true else found.remove(audio.address) }
        val canScan = allowed(Manifest.permission.BLUETOOTH_SCAN)
        _needsScanPermission.value = !canScan
        if (!canScan) return false
        val hit = scan() ?: return false
        if (!connect(hit, audio)) return false
        found[audio.address] = hit
        return true
    }

    /** Looks for up to 6 s; the strongest signal wins, a moment after the first hit. */
    private suspend fun scan(): BluetoothDevice? {
        val scanner = adapter?.bluetoothLeScanner ?: return null
        val hits = mutableMapOf<BluetoothDevice, Int>()
        val first = CompletableDeferred<Unit>()
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                val advertised = result.scanRecord?.serviceUuids.orEmpty().any { it.uuid == SERVICE }
                val name = result.scanRecord?.deviceName ?: runCatching { result.device.name }.getOrNull()
                // Close ones only: somebody else's pair may be in the same room.
                if (result.rssi < MIN_RSSI || !(advertised || isBesName(name))) return
                hits[result.device] = result.rssi
                first.complete(Unit)
            }
            override fun onScanFailed(errorCode: Int) { first.complete(Unit) }
        }
        return try {
            scanner.startScan(null, ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), callback)
            if (withTimeoutOrNull(6_000) { first.await() } != null) delay(1_000)
            hits.maxByOrNull { it.value }?.key
        } catch (_: Exception) { // Bluetooth switched off, permission taken away
            null
        } finally {
            runCatching { scanner.stopScan(callback) }
        }
    }

    private suspend fun connect(ble: BluetoothDevice, audio: BluetoothDevice): Boolean {
        val s = Session()
        session = s
        var ready = false
        try {
            ready = withTimeoutOrNull(15_000) { s.open(ble) } == true && session === s
            if (!ready) return false
            val id = "bt:" + audio.address.lowercase()
            device = audio
            control = BesControl(setOf(Bes.Setting.NOISE), stored(id), { store(id, it) }) { frame -> s.exchange(frame) }
                .also { c -> s.channel.onPush = c::received }
            onReady?.invoke()
            return true
        } finally {
            // Also when the search was cancelled in the middle.
            if (!ready) { s.close(); if (session === s) session = null }
        }
    }

    private fun drop() {
        session?.close()
        session = null
        device = null
        val wasReady = control != null
        control = null
        if (wasReady) onLost?.invoke()
    }

    /** One GATT connection. */
    private inner class Session {
        private var gatt: BluetoothGatt? = null
        private var tx: BluetoothGattCharacteristic? = null
        private var mtu = 23
        private var closed = false
        private var acknowledged: Boolean? = null
        /** The step of [open] that waits for its callback. */
        private var step: CompletableDeferred<Boolean>? = null
        val channel = BesChannel(transmit = ::write)

        private suspend fun step(start: () -> Boolean): Boolean {
            val d = CompletableDeferred<Boolean>()
            step = d
            return !closed && start() && d.await()
        }

        suspend fun open(ble: BluetoothDevice): Boolean {
            val connected = step {
                gatt = ble.connectGatt(context, false, callback, BluetoothDevice.TRANSPORT_LE, BluetoothDevice.PHY_LE_1M_MASK,
                    Handler(Looper.getMainLooper()))
                gatt != null
            }
            val g = gatt
            if (!connected || g == null) return false
            // An EQ is 181 bytes long and should go out in one piece.
            step { g.requestMtu(247) }
            if (!step { g.discoverServices() }) return false
            val service = g.getService(SERVICE) ?: return false
            val out = service.getCharacteristic(UUID.fromString(Bes.TX_UUID)) ?: return false
            val rx = service.getCharacteristic(RX) ?: return false
            val cccd = rx.getDescriptor(CCCD) ?: return false
            tx = out
            g.setCharacteristicNotification(rx, true)
            return step {
                cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                g.writeDescriptor(cccd)
            }
        }

        suspend fun exchange(frame: ByteArray): BesEQ.Reply {
            if (closed) return BesEQ.Reply(null, null)
            acknowledged = null
            val bytes = channel.exchange(frame)
            return BesEQ.Reply(bytes, acknowledged)
        }

        private fun write(frame: ByteArray) {
            val g = gatt ?: return
            val c = tx ?: return
            val confirmed = c.properties and BluetoothGattCharacteristic.PROPERTY_WRITE != 0
            // Without a confirmation Android would cut a frame that does not fit: rather nothing than half an EQ.
            if (!confirmed && frame.size > mtu - 3) return
            if (BuildConfig.DEBUG) Log.d(TAG, "→ " + frame.hex())
            c.writeType = if (confirmed) BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT else BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
            c.value = frame
            g.writeCharacteristic(c)
        }

        fun close() {
            if (closed) return
            closed = true
            step?.complete(false)
            channel.close()
            gatt?.let { runCatching { it.disconnect() }; runCatching { it.close() } }
        }

        private fun received(c: BluetoothGattCharacteristic, value: ByteArray?) {
            if (closed || c.uuid != RX || value == null) return
            if (BuildConfig.DEBUG) Log.d(TAG, "← " + value.hex())
            channel.receive(value)
        }

        private val callback = object : BluetoothGattCallback() {
            override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
                if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                    step?.complete(true)
                } else if (!closed) {
                    val open = session === this@Session && control != null
                    close()
                    if (open) drop()
                }
            }
            override fun onMtuChanged(g: BluetoothGatt, value: Int, status: Int) {
                if (status == BluetoothGatt.GATT_SUCCESS) mtu = value
                step?.complete(true)
            }
            override fun onServicesDiscovered(g: BluetoothGatt, status: Int) { step?.complete(status == BluetoothGatt.GATT_SUCCESS) }
            override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
                step?.complete(status == BluetoothGatt.GATT_SUCCESS)
            }
            override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
                acknowledged = status == BluetoothGatt.GATT_SUCCESS
            }
            @Deprecated("Android 12") // from 13 on the other one is called instead
            override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) = received(c, c.value)
            override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) = received(c, value)
        }
    }

    companion object {
        private const val TAG = "BesLink"
        private const val MIN_RSSI = -70
        private val SERVICE = UUID.fromString(Bes.SERVICE_UUID)
        private val RX = UUID.fromString(Bes.RX_UUID)
        private val CCCD = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        private val NAMES = CloneModels.all.filter { it.guess == "bes" }.flatMap { it.bluetoothNames }
    }
}
