package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Earbuds
import androidx.compose.material.icons.rounded.Equalizer
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.ShortNavigationBar
import androidx.compose.material3.ShortNavigationBarItem
import androidx.compose.material3.SnackbarHost
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import io.github.janhurn9400.flyeq.ui.share.IncomingSheets
import io.github.janhurn9400.flyeq.ui.share.ScannerScreen
import io.github.janhurn9400.flyeq.ui.share.ShareScreen
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import io.github.janhurn9400.flyeq.flyEQUpdater
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R

private enum class Tab(val title: Int) { OVERVIEW(R.string.tab_overview), EQUALIZER(R.string.tab_equalizer), SETTINGS(R.string.tab_settings) }

/** Three tabs like the iPhone app (overview, equalizer, settings); the debug log opens over them. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun HomeScreen(model: AppModel, onRequestPermission: () -> Unit) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    /** Opened over the tabs: null, "log", or "eq:<id>" (the editor). */
    var overlay by rememberSaveable { mutableStateOf<String?>(null) }
    val snackbar = remember { SnackbarHostState() }
    val undoHost = remember { SnackbarHostState() }
    val error by model.error.collectAsStateWithLifecycle()
    val undo by model.undoOffer.collectAsStateWithLifecycle()
    val undoLabel = stringResource(R.string.undo)

    LaunchedEffect(error) {
        val message = error ?: return@LaunchedEffect
        snackbar.showSnackbar(message, withDismissAction = true)
        model.dismissError()
    }
    // The undo bar stays until it is used, dismissed or the 30 s are up (then the offer goes and this is cancelled).
    LaunchedEffect(undo) {
        val offer = undo ?: return@LaunchedEffect
        when (undoHost.showSnackbar(offer.title, actionLabel = undoLabel, withDismissAction = true, duration = SnackbarDuration.Indefinite)) {
            SnackbarResult.ActionPerformed -> model.performUndo()
            SnackbarResult.Dismissed -> model.dismissUndo()
        }
    }

    // Updates from the GitHub releases: at most once a day, while the automatic check is on.
    val context = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(Unit) { if (!model.isDemo) context.flyEQUpdater.checkIfDue() }
    // Predictive back: the open screen shrinks with the back gesture before it closes.
    val back = rememberPredictiveBack(overlay, enabled = overlay != null) { overlay = null }
    // The tabs leave the composition while a screen is open over them; this keeps their scroll position
    // (and that of each tab when switching) instead of starting at the top again.
    val saved = rememberSaveableStateHolder()

    Box(Modifier.fillMaxSize()) {
        // Aura look: the colour blobs behind every page; the pages, bars and cards are see-through.
        val look = LocalAppLook.current
        look.aura?.let { AppAuraBackground(it, look.dark, look.glow) }
        AnimatedContent(
            targetState = overlay,
            transitionSpec = {
                if (targetState != null) (slideInHorizontally { it / 3 } + fadeIn()) togetherWith fadeOut()
                else fadeIn() togetherWith (slideOutHorizontally { it / 3 } + fadeOut())
            },
            label = "overlay",
        ) { current ->
            Box(Modifier.fillMaxSize().predictiveBack(back, current)) { when {
                current == "log" -> LogScreen(model, onBack = { overlay = null })
                current?.startsWith("eq:") == true -> EQEditorScreen(model, current.removePrefix("eq:"), onBack = { overlay = null },
                    onShare = { overlay = "share:$it" })
                current?.startsWith("share:") == true -> ShareScreen(model, current.removePrefix("share:"), onBack = { overlay = null })
                current == "hearing" || current == "hearing:adjust" ->
                    HearingTestScreen(model, adjust = current == "hearing:adjust", onBack = { overlay = null },
                        onFindSound = { overlay = "sound" })
                current == "sound" -> SoundFinderScreen(model, onBack = { overlay = null })
                current == "scan" || current == "scan:transfer" -> {
                    val transfer = current == "scan:transfer"
                    ScannerScreen(if (transfer) R.string.scan_hint_transfer else R.string.scan_hint,
                        onFound = { overlay = null; model.openLink(it, transfer) }, onBack = { overlay = null })
                }
                else -> Scaffold(
                    bottomBar = {
                        ShortNavigationBar(containerColor = paneColor()) {
                            Tab.entries.forEachIndexed { i, t ->
                                ShortNavigationBarItem(
                                    selected = tab == i,
                                    onClick = { tab = i },
                                    icon = {
                                        Icon(
                                            when (t) {
                                                Tab.OVERVIEW -> Icons.Rounded.Earbuds
                                                Tab.EQUALIZER -> Icons.Rounded.Equalizer
                                                Tab.SETTINGS -> Icons.Rounded.Settings
                                            },
                                            contentDescription = null,
                                        )
                                    },
                                    label = { Text(stringResource(t.title)) },
                                )
                            }
                        }
                    },
                ) { padding ->
                    val showLog = { overlay = "log" }
                    saved.SaveableStateProvider(Tab.entries[tab].name) { when (Tab.entries[tab]) {
                        Tab.OVERVIEW -> OverviewScreen(model, padding, onRequestPermission, onShowLog = showLog)
                        Tab.EQUALIZER -> EqualizerScreen(model, padding, onShowLog = showLog, onEdit = { overlay = "eq:$it" },
                            onShare = { overlay = "share:$it" }, onScan = { overlay = "scan" }, onFindSound = { overlay = "sound" })
                        Tab.SETTINGS -> SettingsScreen(model, padding, onShowLog = showLog, onScanTransfer = { overlay = "scan:transfer" },
                            onHearing = { overlay = if (it) "hearing:adjust" else "hearing" }, onFindSound = { overlay = "sound" })
                    } }
                }
            } }
        }
        IncomingSheets(model)
        Column(
            Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = if (overlay == null) 72.dp else 8.dp),
        ) {
            SnackbarHost(undoHost)
            SnackbarHost(snackbar)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackTopBar(title: String, onBack: () -> Unit) {
    TopAppBar(
            colors = barColors(),
        title = { Text(title) },
        navigationIcon = {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = stringResource(R.string.back))
            }
        },
    )
}

@Composable
fun LogAction(onClick: () -> Unit) {
    IconButton(onClick = onClick) {
        Icon(Icons.Rounded.Terminal, contentDescription = stringResource(R.string.debug_log))
    }
}
