package io.github.janhurn9400.flyeq

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.content.ContextCompat
import io.github.janhurn9400.flyeq.ui.FlyEQTheme
import io.github.janhurn9400.flyeq.ui.HomeScreen

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()

    private val askPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) model.permissionGranted()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Debug builds only: simulated buds, no Bluetooth (adb … --ez demo true). Must be set before the model exists.
        if (BuildConfig.DEBUG && intent.getBooleanExtra("demo", false)) DemoMode.enabled = true
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            FlyEQTheme {
                HomeScreen(model, onRequestPermission = ::requestPermission)
            }
        }
        if (!model.isDemo && !hasPermission()) requestPermission()
    }

    override fun onStart() {
        super.onStart()
        model.start()
    }

    private fun hasPermission() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission() {
        askPermission.launch(Manifest.permission.BLUETOOTH_CONNECT)
    }
}
