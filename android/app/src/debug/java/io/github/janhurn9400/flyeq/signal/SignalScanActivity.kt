package io.github.janhurn9400.flyeq.signal

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import io.github.janhurn9400.flyeq.ui.ActionGroup
import io.github.janhurn9400.flyeq.ui.BackTopBar
import io.github.janhurn9400.flyeq.ui.Button
import io.github.janhurn9400.flyeq.ui.ButtonLabel
import io.github.janhurn9400.flyeq.ui.FilledTonalButton
import io.github.janhurn9400.flyeq.ui.FlyEQTheme
import io.github.janhurn9400.flyeq.ui.LocalPageColor
import io.github.janhurn9400.flyeq.ui.Section
import io.github.janhurn9400.flyeq.ui.Switch
import io.github.janhurn9400.flyeq.ui.cardShape
import io.github.janhurn9400.flyeq.ui.fadesUnderBar
import io.github.janhurn9400.flyeq.ui.paneColor
import io.github.janhurn9400.flyeq.ui.share.shareFile
import org.json.JSONObject

/**
 * Debug builds only: shows the pop-up signals earbuds nearby send (company `0x004C`, type `0x07`) and shares them as
 * text. It answers what the real earbuds send when the case opens, when they are taken out and while connected.
 * `--ez sample true` fills it with the test vectors, for the emulator.
 */
class SignalScanActivity : ComponentActivity() {
    private val scan by viewModels<SignalScan>()
    private val ask = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        if (allowed()) scan.start() else scan.error = "Listening needs the permission for nearby devices."
    }

    private fun allowed() = PERMISSIONS.all { ContextCompat.checkSelfPermission(this, it) == PackageManager.PERMISSION_GRANTED }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Android pauses open scans with the screen off.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (savedInstanceState == null && intent.getBooleanExtra("sample", false)) sample()
        setContent {
            FlyEQTheme {
                SignalScanScreen(scan, onBack = ::finish,
                    onStart = { if (allowed()) scan.start() else ask.launch(PERMISSIONS) },
                    onShare = { shareFile(this, scan.report().toByteArray(), "FlyEQ-Signals.txt", "text/plain") })
            }
        }
    }

    private fun sample() {
        val signals = JSONObject(assets.open("proximity-signals.json").use { it.readBytes().decodeToString() }).getJSONArray("signals")
        scan.mark("Sample data")
        for (i in 0 until signals.length()) {
            val hex = signals.getJSONObject(i).getString("hex")
            repeat(i + 1) { scan.heard(ByteArray(hex.length / 2) { b -> hex.substring(b * 2, b * 2 + 2).toInt(16).toByte() }, "02:00:00:00:00:%02X".format(i), -45 - i) }
        }
    }

    private companion object {
        val PERMISSIONS = arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SignalScanScreen(scan: SignalScan, onBack: () -> Unit, onStart: () -> Unit, onShare: () -> Unit) {
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    Scaffold(Modifier.background(LocalPageColor.current).nestedScroll(scroll.nestedScrollConnection),
        topBar = { BackTopBar("Pop-up Signals", onBack, scroll) }) { padding ->
        LazyColumn(Modifier.fillMaxSize().fadesUnderBar(scroll, padding.calculateTopPadding()),
            contentPadding = PaddingValues(16.dp, padding.calculateTopPadding() + 8.dp, 16.dp, padding.calculateBottomPadding() + 16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            item(key = "intro") {
                Text("Listens only and sends nothing to the earbuds. Addresses are masked, also in what you share.",
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            item(key = "actions") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    ActionGroup(
                        { m -> Button({ if (scan.running) scan.stop() else onStart() }, m) { ButtonLabel(if (scan.running) "Stop" else "Listen") } },
                        { m -> FilledTonalButton(onShare, m, enabled = scan.entries.isNotEmpty()) { ButtonLabel("Share") } },
                        { m -> FilledTonalButton(scan::clear, m, enabled = scan.entries.isNotEmpty()) { ButtonLabel("Clear") } },
                    )
                    AnimatedVisibility(scan.error != null) {
                        Text(scan.error.orEmpty(), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.error)
                    }
                }
            }
            item(key = "marks") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Tap right when you do it", style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(start = 4.dp))
                    for (row in MARKS) ActionGroup(*row.map { mark ->
                        val button: @Composable (Modifier) -> Unit = { m ->
                            FilledTonalButton({ scan.mark(mark) }, m, enabled = scan.running) { ButtonLabel(mark) }
                        }
                        button
                    }.toTypedArray())
                }
            }
            item(key = "options") {
                Section(null) {
                    SwitchRow("Only close signals", "Leaves out weaker than ${SignalScan.CLOSE} dBm, mostly other people's", scan.closeOnly) { scan.closeOnly = it }
                    SwitchRow("Hardware filter", "Turn off if nothing arrives", scan.hardwareFilter, scan::useHardwareFilter)
                }
            }
            items(scan.entries.asReversed(), key = { it.id }) { EntryCard(it, Modifier.animateItem()) }
        }
    }
}

private val MARKS = listOf(listOf("Case opened", "Case closed"), listOf("Taken out", "Put back"), listOf("Music on", "Music off"))

@Composable
private fun SwitchRow(title: String, detail: String, on: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().toggleable(on, role = Role.Switch, onValueChange = onChange).padding(16.dp, 12.dp),
        Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(on, null)
    }
}

@Composable
private fun EntryCard(e: Entry, modifier: Modifier) {
    val quiet = MaterialTheme.colorScheme.onSurfaceVariant
    val s = e.signal
    if (s == null) {
        Row(modifier.fillMaxWidth().padding(horizontal = 4.dp), Arrangement.SpaceBetween) {
            Text(e.mark.orEmpty(), style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary)
            Text(SignalScan.clock(e.first), style = MaterialTheme.typography.labelMedium, color = quiet)
        }
        return
    }
    Column(modifier.fillMaxWidth().clip(cardShape).background(paneColor()).padding(16.dp), Arrangement.spacedBy(4.dp)) {
        Text("${SignalScan.clock(e.first)} to ${SignalScan.clock(e.last)}", style = MaterialTheme.typography.labelMedium, color = quiet)
        Text("${e.count} times, up to ${e.strongest} dBm, from ${e.sender}", style = MaterialTheme.typography.labelMedium, color = quiet)
        SignalScan.describe(e).forEach { Text(it, style = MaterialTheme.typography.bodyMedium) }
        Text(s.maskedHex(), style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace, color = quiet)
    }
}
