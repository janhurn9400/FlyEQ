package io.github.janhurn9400.flyeq.ui

import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import io.github.janhurn9400.flyeq.Connection
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.popup.NearbyEarbuds
import io.github.janhurn9400.flyeq.popup.NearbyEarbuds.Stage
import io.github.janhurn9400.flyeq.popup.NearbyPicture

/** Listens for earbuds in pairing mode next to the phone while this is on screen and nothing is connected. */
@Composable
fun rememberNearbyEarbuds(c: Connection): NearbyEarbuds.InApp? {
    val context = LocalContext.current.applicationContext
    val owner = LocalLifecycleOwner.current
    val waits = c is Connection.Searching || c is Connection.Reconnecting
    LaunchedEffect(waits, owner) {
        if (waits) owner.lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) { NearbyEarbuds.search(context) }
    }
    val found by NearbyEarbuds.inApp.collectAsStateWithLifecycle()
    return found.takeIf { c !is Connection.Ready }
}

/** They were found, are being connected, or what came of it. Earbuds FlyEQ can work with go on to [WelcomeSheet]. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun NearbyEarbudsCard(n: NearbyEarbuds.InApp, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val (title, detail, bluetooth) = when (n.stage) {
        Stage.FOUND -> Triple(stringResource(if (n.found.headphones) R.string.ne_title_max else R.string.ne_title),
            n.found.model?.let { stringResource(R.string.ne_detail, it) } ?: stringResource(R.string.ne_detail_unknown), false)
        Stage.CONNECTING -> Triple(stringResource(R.string.ne_connecting), stringResource(R.string.ne_connecting_detail), false)
        Stage.RESULT -> NearbyEarbuds.words(context, n.support, n.name)
    }
    val motion = MaterialTheme.motionScheme
    Card(modifier.fillMaxWidth(), shape = cardShape, colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Column(Modifier.fillMaxWidth().padding(16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            key(n.found.address) { NearbyPicture(n.found.shape.takeIf { !n.found.headphones }, Modifier.widthIn(max = 160.dp).fillMaxWidth()) }
            SwapText(title, title, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center), color = MaterialTheme.colorScheme.onSurface)
            SwapText(detail, detail, Modifier.widthIn(max = 420.dp), style = MaterialTheme.typography.bodyMedium.copy(textAlign = TextAlign.Center))
            AnimatedContent(n.stage, Modifier.fillMaxWidth().padding(top = 8.dp), transitionSpec = { fadeThrough(motion) }, label = "actions", contentAlignment = Alignment.Center) { s ->
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    when (s) {
                        Stage.CONNECTING -> LoadingIndicator(Modifier.size(48.dp))
                        else -> ActionGroup({ m -> FilledTonalButton(onClick = { NearbyEarbuds.dismiss(context) }, modifier = m) {
                            ButtonLabel(stringResource(if (s == Stage.FOUND) R.string.not_now else R.string.done)) } },
                            *listOfNotNull<@Composable (Modifier) -> Unit>(
                                if (s == Stage.FOUND) ({ m -> Button(onClick = { NearbyEarbuds.connect(context) }, modifier = m) { ButtonLabel(stringResource(R.string.ne_connect)) } })
                                else if (bluetooth) ({ m -> Button(onClick = { context.openBluetoothSettings() }, modifier = m) { ButtonLabel(stringResource(R.string.ne_bluetooth)) } })
                                else null).toTypedArray())
                    }
                }
            }
        }
    }
}

/** For earbuds FlyEQ does not hear by itself, and those the phone knows already. */
@Composable
fun BluetoothSettingsButton() {
    val context = LocalContext.current
    FilledTonalButton(onClick = { context.openBluetoothSettings() }) { ButtonLabel(stringResource(R.string.ne_bluetooth)) }
}

private fun Context.openBluetoothSettings() { runCatching { startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) } }
