package io.github.janhurn9400.flyeq.bt

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.pm.PackageManager
import android.util.Log
import androidx.core.content.ContextCompat
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.race.Bes
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.IOException
import java.util.UUID

/**
 * Best-effort read-only probe for BES2600 earbuds (HBluetooth app, issue #13) over **BLE GATT**. The rest of FlyEQ
 * Android talks RFCOMM; BES clones publish a BLE GATT service instead, so this is the one GATT path in the app. It
 * connects to one already-connected device, discovers the BES service, subscribes to the notify characteristic, writes
 * **only** the five getters from [Bes.Read] — each checked by [Bes.Guard] first — collects the raw reply and
 * disconnects. It writes nothing else. Needs `BLUETOOTH_CONNECT` (no scan). The BES GATT details are unverified on real
 * hardware; if these aren't BES buds the service isn't found and the test reports that. Mirrors iOS `BESReadProbe`.
 */
@SuppressLint("MissingPermission", "DEPRECATION")
class BesGatt(private val context: Context, private val adapter: BluetoothAdapter) {

    data class Answer(val read: Bes.Read, val raw: ByteArray?, val crcOk: Boolean?)
    data class Result(val deviceName: String?, val answers: List<Answer>)

    private val service = UUID.fromString(Bes.SERVICE_UUID)
    private val txUuid = UUID.fromString(Bes.TX_UUID)
    private val rxUuid = UUID.fromString(Bes.RX_UUID)
    private val cccd = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    private var connected = CompletableDeferred<Boolean>()
    private var discovered = CompletableDeferred<Boolean>()
    private var notifyReady = CompletableDeferred<Boolean>()
    private var reply: CompletableDeferred<Unit>? = null
    private val buffer = ArrayList<Byte>()

    private fun hasPermission(): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * Runs the getters on the device at [address], which must be one that is connected for audio right now (connecting
     * to another would page it). Throws with a reason when the channel or the BES service cannot be opened.
     */
    suspend fun probe(address: String, connectedAddresses: Set<String>): Result = withContext(Dispatchers.IO) {
        if (!hasPermission() || !adapter.isEnabled) throw IOException("Bluetooth off or no permission")
        if (address !in connectedAddresses) throw IOException("Device not connected")
        val device = adapter.getRemoteDevice(address)

        var gatt: BluetoothGatt? = null
        try {
            gatt = device.connectGatt(context, false, callback, BluetoothDevice_TRANSPORT_LE)
                ?: throw IOException("Could not open a GATT connection")
            if (withTimeoutOrNull(10_000) { connected.await() } != true) throw IOException("Could not connect")
            if (gatt.discoverServices().not()) throw IOException("Service discovery did not start")
            if (withTimeoutOrNull(10_000) { discovered.await() } != true) throw IOException("Service discovery failed")

            val svc = gatt.getService(service) ?: throw IOException("No BES service on this device")
            val tx = svc.getCharacteristic(txUuid) ?: throw IOException("No BES write characteristic")
            val rx = svc.getCharacteristic(rxUuid) ?: throw IOException("No BES notify characteristic")

            gatt.setCharacteristicNotification(rx, true)
            rx.getDescriptor(cccd)?.let { d ->
                d.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                gatt.writeDescriptor(d)
                withTimeoutOrNull(5_000) { notifyReady.await() }
            }

            val writeType =
                if (tx.properties and BluetoothGattCharacteristic.PROPERTY_WRITE != 0)
                    BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                else BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE

            val answers = ArrayList<Answer>()
            for (read in Bes.Read.entries) {
                val frame = read.frame
                check(Bes.Guard.check(frame)) { "BES guard blocked ${frame.hex()}" }
                buffer.clear()
                reply = CompletableDeferred()
                tx.writeType = writeType
                tx.value = frame
                if (BuildConfig.DEBUG) Log.d(TAG, "bes → ${frame.hex()}")
                gatt.writeCharacteristic(tx)
                withTimeoutOrNull(Bes.TIMEOUT_MS) { reply?.await() }
                val raw = buffer.toByteArray().takeIf { it.isNotEmpty() }
                if (BuildConfig.DEBUG) Log.d(TAG, "bes ← ${raw?.hex() ?: "–"}")
                answers.add(Answer(read, raw, raw?.let { Bes.replyCrcValid(it) }))
            }
            Result(deviceName = device.name, answers = answers)
        } finally {
            runCatching { gatt?.disconnect() }
            runCatching { gatt?.close() }
        }
    }

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) connected.completeIfPending(true)
            else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                connected.completeIfPending(false); discovered.completeIfPending(false)
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            discovered.completeIfPending(status == BluetoothGatt.GATT_SUCCESS)
        }

        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            notifyReady.completeIfPending(status == BluetoothGatt.GATT_SUCCESS)
        }

        override fun onCharacteristicChanged(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            if (characteristic.uuid != rxUuid) return
            characteristic.value?.let { buffer.addAll(it.toList()) }
            // Finish once one full A5-framed reply has arrived, including the trailing CRC byte
            // (total = A5 00 len = 3 + body + 1 CRC = 3 + length byte at offset 2).
            if (buffer.size >= 3 && buffer[0] == 0xA5.toByte() && buffer.size >= 3 + (buffer[2].toInt() and 0xFF)) {
                reply?.completeIfPending(Unit)
            }
        }
    }

    private fun <T> CompletableDeferred<T>.completeIfPending(value: T) {
        if (!isCompleted) complete(value)
    }

    companion object {
        private const val TAG = "BesGatt"
        // BluetoothDevice.TRANSPORT_LE, inlined to avoid importing the whole class only for one constant.
        private const val BluetoothDevice_TRANSPORT_LE = 2
    }
}

private fun ByteArray.hex() = joinToString(" ") { "%02X".format(it) }
