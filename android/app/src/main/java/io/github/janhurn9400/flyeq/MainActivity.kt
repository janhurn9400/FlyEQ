package io.github.janhurn9400.flyeq

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.background
import android.Manifest
import android.content.pm.PackageManager
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.core.content.IntentCompat
import androidx.lifecycle.lifecycleScope
import io.github.janhurn9400.flyeq.race.SharedPreset
import io.github.janhurn9400.flyeq.ui.share.QRReader
import io.github.janhurn9400.flyeq.ui.share.linksInImage
import io.github.janhurn9400.flyeq.ui.share.readLimited
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import io.github.janhurn9400.flyeq.popup.BatteryPopups
import io.github.janhurn9400.flyeq.ui.FlyEQTheme
import io.github.janhurn9400.flyeq.ui.HomeScreen
import io.github.janhurn9400.flyeq.ui.Setup
import io.github.janhurn9400.flyeq.ui.SetupScreen
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue

class MainActivity : ComponentActivity() {
    private val model: AppModel get() = flyEQ

    private val askPermission = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { granted ->
        if (granted.values.any { it }) model.permissionGranted()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Debug builds only: simulated buds, no Bluetooth (adb … --ez demo true). Must be set before the model exists.
        if (BuildConfig.DEBUG && intent.getBooleanExtra("demo", false)) DemoMode.enabled = true
        // Debug: `--ez demoHR true` = demo buds that look like an HR build and answer the HR check.
        if (BuildConfig.DEBUG && intent.getBooleanExtra("demoHR", false)) { DemoMode.enabled = true; DemoMode.hr = true }
        // Debug: `--ez demoMax true` = simulated Max V3 TB headphones (live EQ, Clean Bass, colour).
        if (BuildConfig.DEBUG && intent.getBooleanExtra("demoMax", false)) { DemoMode.enabled = true; DemoMode.max = true }
        // Debug: with `demoMax`, so many reads of the bass fix data are not answered by the second cup (`--ei demoLost 1`).
        if (BuildConfig.DEBUG) DemoMode.lostReads = intent.getIntExtra("demoLost", 0)
        // Debug: `--ez demoBES true` = simulated BES2600 earbuds; `demoBESForeign`: holding an EQ from another app.
        if (BuildConfig.DEBUG) {
            DemoMode.besForeign = intent.getBooleanExtra("demoBESForeign", false)
            if (DemoMode.besForeign || intent.getBooleanExtra("demoBES", false)) { DemoMode.enabled = true; DemoMode.bes = true }
        }
        // Debug: `--ez demoHuilian true` adds simulated Huilian earbuds to the report for unknown earbuds.
        if (BuildConfig.DEBUG && intent.getBooleanExtra("demoHuilian", false)) DemoMode.huilian = true
        // Debug: `--es demoName "<name>"` names the demo buds and hides the "Demo" badge, for screenshots.
        if (BuildConfig.DEBUG) DemoMode.silent = intent.getBooleanExtra("demoSilent", false)
        if (BuildConfig.DEBUG) intent.getStringExtra("demoName")?.let { DemoMode.name = it; DemoMode.screenshots = true }
        if (BuildConfig.DEBUG) { DemoMode.model = intent.getStringExtra("demoModel"); DemoMode.signals = intent.getStringExtra("demoSignals") }
        super.onCreate(savedInstanceState)
        // Debug: `--ez showSetup true` shows the first-launch setup again.
        val showSetup = !Setup.isDone(this) || (BuildConfig.DEBUG && intent.getBooleanExtra("showSetup", false))
        enableEdgeToEdge()
        setContent {
            val dark = io.github.janhurn9400.flyeq.ui.rememberAppDark()
            // Status and navigation bar icons follow the app's light or dark mode, not only the system's.
            androidx.compose.runtime.LaunchedEffect(dark) {
                val style = if (dark) androidx.activity.SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
                else androidx.activity.SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
                enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
            }
            var setup by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(showSetup) }
            // What the setup's last step chose to open next (the hearing test or Find my sound).
            // Debug: `--es task sound` or `--es task hearing:sample` opens that sheet right away, `--es task page:help` that page, for screenshots.
            val debugTask = if (BuildConfig.DEBUG) intent.getStringExtra("task") else null
            var afterSetup by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(debugTask) }
            FlyEQTheme(dark) {
                androidx.compose.runtime.CompositionLocalProvider(io.github.janhurn9400.flyeq.ui.LocalShowSetup provides { setup = true }) {
                androidx.compose.animation.Crossfade(setup,
                    androidx.compose.ui.Modifier.fillMaxSize().background(io.github.janhurn9400.flyeq.ui.LocalPageColor.current),
                    label = "setup") { s ->
                    if (s) SetupScreen(model, onRequestPermission = ::requestPermission) { task ->
                        Setup.finish(this@MainActivity); afterSetup = task; setup = false
                    } else HomeScreen(model, onRequestPermission = ::requestPermission, initialTask = afterSetup)
                }
                }
            }
        }
        // During the first launch the earbuds step asks for Bluetooth, after explaining why.
        if (!model.isDemo && !hasPermission() && !showSetup) requestPermission()
        // Updated from a version without the search: Android grants it without a dialog, as the group is allowed already.
        lifecycleScope.launch {
            model.needsScanPermission.first { it }
            if (hasPermission() && lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED)) requestPermission()
        }
        if (savedInstanceState == null) handle(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    /** A shared preset arriving from outside: link, file, or a picture with a QR code. Shown for confirmation only. */
    private fun handle(intent: Intent?) {
        intent ?: return
        val data = intent.data
        when (intent.action) {
            Intent.ACTION_VIEW -> when {
                data == null -> return
                data.scheme == SharedPreset.SCHEME -> model.openLink(data.toString())
                else -> readFile(data)
            }
            Intent.ACTION_SEND -> {
                val uri = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                when {
                    uri != null && intent.type?.startsWith("image/") == true -> lifecycleScope.launch {
                        val link = withContext(Dispatchers.Default) { linksInImage(this@MainActivity, uri) }.firstOrNull()
                        if (link == null) model.reportImportError(getString(R.string.import_no_qr)) else model.openLink(link)
                    }
                    uri != null -> readFile(uri)
                    text != null -> QRReader.linkInText(text)?.let(model::openLink)
                }
            }
        }
    }

    private fun readFile(uri: Uri) {
        lifecycleScope.launch {
            val bytes = withContext(Dispatchers.IO) { readLimited(this@MainActivity, uri) }
            if (bytes == null) model.reportImportError(getString(R.string.import_not_preset)) else model.openFile(bytes)
        }
    }

    override fun onStart() {
        super.onStart()
        model.uiVisible = true // also (re)connects
        BatteryPopups.appVisible = true
    }

    override fun onStop() {
        super.onStop()
        model.uiVisible = false
        BatteryPopups.appVisible = false
        BatteryPopups.watch(this) // earbuds may have been added or removed
    }

    private fun hasPermission() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission() {
        // One question ("Nearby devices"). The search is for BES2600 earbuds (`BesLink`) and new earbuds nearby (`NearbyEarbuds`).
        askPermission.launch(arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN))
    }
}
