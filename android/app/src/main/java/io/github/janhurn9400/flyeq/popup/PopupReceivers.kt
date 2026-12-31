package io.github.janhurn9400.flyeq.popup

import android.bluetooth.BluetoothDevice
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanResult
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.IntentCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

private fun BroadcastReceiver.work(block: suspend () -> Unit) {
    val pending = goAsync()
    CoroutineScope(Dispatchers.Default).launch { try { block() } finally { pending.finish() } }
}

/** The Bluetooth chip heard the user's own earbuds, or ones in pairing mode ([NearbyEarbuds]), or the phone or FlyEQ was restarted. Enabled with [BatteryPopups]. */
class PopupSignalReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION -> {
                val results = IntentCompat.getParcelableArrayListExtra(intent, BluetoothLeScanner.EXTRA_LIST_SCAN_RESULT, ScanResult::class.java)
                val signals = results?.mapNotNull(BatteryPopups::signal).orEmpty()
                val own = signals.lastOrNull { BatteryPopups.isOwn(context, it.address) }
                if (own != null) work { BatteryPopups.noticed(context, own.address, own) }
                else if (signals.isNotEmpty()) work { NearbyEarbuds.heard(context, results.orEmpty()) }
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> BatteryPopups.watch(context, force = true)
        }
    }

    companion object {
        const val ACTION = "io.github.janhurn9400.flyeq.POPUP_SIGNAL"
    }
}

/** A Bluetooth device connected to the phone: one of the profiles' earbuds? Enabled with [BatteryPopups]. */
class PopupConnectionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != BluetoothDevice.ACTION_ACL_CONNECTED) return
        val device = IntentCompat.getParcelableExtra(intent, BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java) ?: return
        // Bluetooth may have been off in between, which ends the search.
        BatteryPopups.watch(context)
        work { BatteryPopups.noticed(context, device.address) }
    }
}
