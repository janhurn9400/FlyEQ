package io.github.janhurn9400.flyeq.signal

import android.app.ActivityManager
import android.content.Intent
import android.os.Bundle
import android.os.Process
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.MainActivity
import io.github.janhurn9400.flyeq.ProfileStore
import io.github.janhurn9400.flyeq.ui.Button
import io.github.janhurn9400.flyeq.ui.ButtonLabel
import io.github.janhurn9400.flyeq.ui.ConnectedChoice
import io.github.janhurn9400.flyeq.ui.FilledTonalButton
import io.github.janhurn9400.flyeq.ui.FlyEQTheme
import io.github.janhurn9400.flyeq.ui.LocalPageColor

/**
 * Debug builds only: plays what happens when new earbuds connect, with simulated ones, as often as wanted. Runs in a process of
 * its own, because FlyEQ decides at its start whether it is in demo mode: it is ended and started anew each time.
 */
class AddTestActivity : ComponentActivity() {
    private class Buds(val title: String, val model: String)
    private val buds = listOf(Buds("Pro 2", "tb-pro2-v5.3"), Buds("Pro 3", "tb-pro3-v7"), Buds("No Tips", "tb-4-v3"), Buds("Max", "tb-max-v3"))
    private val signals = listOf("opens", "connects", "nothing")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { FlyEQTheme { Page() } }
    }

    @Composable
    private fun Page() {
        var which by rememberSaveable { mutableIntStateOf(0) }
        var signal by rememberSaveable { mutableIntStateOf(0) }
        Column(Modifier.fillMaxSize().background(LocalPageColor.current).safeDrawingPadding().verticalScroll(rememberScrollState()).padding(24.dp).widthIn(max = 480.dp),
            Arrangement.spacedBy(12.dp)) {
            Text("Add Earbuds Test", style = MaterialTheme.typography.headlineMedium, color = MaterialTheme.colorScheme.onSurface)
            Text("Simulated earbuds. No Bluetooth, and your own settings stay as they are.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Label("Earbuds")
            ConnectedChoice(buds.map { it.title }, which, Modifier.fillMaxWidth()) { which = it }
            Label("The signal check finds")
            ConnectedChoice(listOf("Case Opens", "Connects", "Nothing"), signal, Modifier.fillMaxWidth()) { signal = it }
            Button(onClick = { play(buds[which], signals[signal]) }, modifier = Modifier.fillMaxWidth().padding(top = 12.dp)) { ButtonLabel("Play") }
            FilledTonalButton(onClick = { restart(Intent()) }, modifier = Modifier.fillMaxWidth()) { ButtonLabel("Open FlyEQ Without the Demo") }
        }
    }

    @Composable
    private fun Label(text: String) = Text(text, Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary)

    private fun play(b: Buds, signal: String) = restart(Intent().putExtra("demo", true).putExtra("demoMax", b.title == "Max")
        .putExtra("demoModel", b.model).putExtra("demoSignals", signal).putExtra("demoName", "$NAME${System.currentTimeMillis() % 100_000}"))

    private fun restart(extras: Intent) {
        getSystemService(ActivityManager::class.java).runningAppProcesses.orEmpty().filter { it.processName == packageName }.forEach { Process.killProcess(it.pid) }
        // The pairs added in earlier rounds; other demo profiles stay.
        val store = ProfileStore(this, demo = true)
        store.save(store.load().filter { p -> p.linkIDs.none { it.startsWith("name:$NAME") } })
        // Written before the other process reads it.
        window.decorView.postDelayed({
            startActivity(Intent(this, MainActivity::class.java).putExtras(extras).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        }, 400)
    }

    private companion object { const val NAME = "Add Test " }
}
