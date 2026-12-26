package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.background
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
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
import androidx.compose.runtime.saveable.SaveableStateHolder
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.toMutableStateList
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.animation.SharedTransitionLayout
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.ui.NavDisplay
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
import androidx.compose.ui.draw.clip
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
fun HomeScreen(model: AppModel, onRequestPermission: () -> Unit, initialTask: String? = null) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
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
    // The undo bar stays until it is used, dismissed or the 10 s are up (then the offer goes and this is cancelled).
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
    // The pages over the tabs, as a back stack: "home", "log", "eq:<id>" (the editor; "new:<id>" when the button for
    // a new EQ opened it), "share:<id>", "settings:<SettingsPage>", "hearing", "hearing:adjust", "sound", "scan", "scan:transfer".
    val stack = rememberSaveable(saver = listSaver({ it.toList() }, { it.toMutableStateList() })) { mutableStateListOf(HOME) }
    // Pages turn into cards only along the back gesture (as the system does between screens), not when a button
    // opens or closes them.
    var backGesture by remember { mutableStateOf(false) }
    val dispatcher = androidx.navigationevent.compose.LocalNavigationEventDispatcherOwner.current?.navigationEventDispatcher
    LaunchedEffect(dispatcher) {
        dispatcher?.transitionState?.collect { if (it is androidx.navigationevent.NavigationEventTransitionState.InProgress) backGesture = true }
    }
    fun open(page: String) { backGesture = false; stack.add(page) }
    fun pop() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    // The system's back (gesture or button): always the card animation. A quick flick reaches NavDisplay without
    // gesture progress and would otherwise get the plain pop (a short slide and fade), so the card plays by itself.
    fun systemBack() { backGesture = true; pop() }
    fun close() { backGesture = false; pop() }
    // The tabs keep their scroll position (and that of each tab when switching) while a page is open over them.
    val saved = rememberSaveableStateHolder()
    // The hearing test and Find my sound open as a sheet over the app: "hearing", "hearing:adjust" or "sound".
    var task by rememberSaveable { mutableStateOf(initialTask) }
    val scheme = MaterialTheme.motionScheme
    val distance = sharedAxisDistance()

    Box(Modifier.fillMaxSize()) {
        val look = LocalAppLook.current
        SharedTransitionLayout {
            CompositionLocalProvider(LocalSharedTransition provides this) {
                NavDisplay(
                    backStack = stack,
                    onBack = ::systemBack,
                    sharedTransitionScope = this,
                    // Pages slide along the shared X axis; the back gesture shrinks the page (Material predictive back).
                    transitionSpec = { sharedAxisX(scheme, distance, forward = true) },
                    popTransitionSpec = {
                        if (backGesture) predictiveBackPop(androidx.navigationevent.NavigationEvent.EDGE_LEFT)
                        else sharedAxisX(scheme, distance, forward = false)
                    },
                    predictivePopTransitionSpec = { edge -> predictiveBackPop(edge) },
                    entryProvider = { page ->
                        val metadata = when {
                            // Pages that grow out of the element that opened them, and the camera, fade through.
                            containerKey(page) != null || page.startsWith("scan") ->
                                NavDisplay.transitionSpec { fadeThrough(scheme) } + NavDisplay.popTransitionSpec { fadeThrough(scheme) }
                            else -> emptyMap()
                        }
                        NavEntry(page, metadata = metadata) {
                            CompositionLocalProvider(LocalPageAnimation provides androidx.navigation3.ui.LocalNavAnimatedContentScope.current,
                                LocalBackGesture provides backGesture) {
                            // Every page stands on its own background (in the Aura look its own aura), so it moves as a
                            // whole in transitions and along the back gesture.
                            Box(Modifier.fillMaxSize().then(containerKey(page)?.let { Modifier.containerTransform(it) } ?: Modifier)
                                .backGestureCard().background(LocalPageColor.current)) {
                                look.aura?.let { AppAuraBackground(it, look.dark, look.glow) }
                                Page(page, model, onRequestPermission, saved, tab, { tab = it }, ::open, ::close, { task = it })
                            }
                            }
                        }
                    },
                )
            }
        }
        task?.let { t ->
            // key: the hearing result opens Find my sound as a new sheet in its place.
            androidx.compose.runtime.key(t) {
                TaskSheet(onDismiss = { task = null }) { guard, closeSheet ->
                    if (t == "sound") SoundFinderScreen(model, guard, onBack = closeSheet)
                    else HearingTestScreen(model, adjust = t == "hearing:adjust", guard, onBack = closeSheet,
                        onFindSound = { task = "sound" }, sample = t == "hearing:sample")
                }
            }
        }
        IncomingSheets(model)
        Column(
            Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = if (stack.size == 1) 72.dp else 8.dp),
        ) {
            SnackbarHost(undoHost)
            SnackbarHost(snackbar)
        }
    }
}

private const val HOME = "home"

/**
 * The element a page grows out of (container transform), by the page it opens; null: the page slides in on the
 * shared X axis. Material keeps the container transform for cards and buttons (the New EQ button); a list row
 * that grows into a whole page distorts the page, so rows open their pages on the shared axis.
 */
private fun containerKey(page: String): String? = if (page.startsWith("new:")) "new-eq" else null

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Page(
    page: String, model: AppModel, onRequestPermission: () -> Unit, saved: SaveableStateHolder,
    tab: Int, onTab: (Int) -> Unit, open: (String) -> Unit, close: () -> Unit, openTask: (String) -> Unit,
) {
    when {
        page == "log" -> LogScreen(model, onBack = close)
        page == "battery" -> BatteryScreen(model, onBack = close)
        page == "gallery" -> io.github.janhurn9400.flyeq.ui.share.GalleryScreen(model, onBack = close, onFindSound = { openTask("sound") })
        page.startsWith("settings:") -> SettingsPageScreen(model, SettingsPage.valueOf(page.removePrefix("settings:")), onBack = close,
            onShowLog = { open("log") }, onScanTransfer = { open("scan:transfer") })
        page.startsWith("describe:") -> DescribeScreen(model, page.removePrefix("describe:"), onBack = close,
            // A wish on another base became a new EQ: its editor takes the place of the old one's.
            onCreated = { close(); close(); open("eq:$it") })
        page.startsWith("eq:") || page.startsWith("new:") ->
            EQEditorScreen(model, page.substringAfter(':'), onBack = close, onShare = { open("share:$it") },
                onFindSound = { openTask("sound") }, onDescribe = { open("describe:$it") })
        page.startsWith("share:") -> ShareScreen(model, page.removePrefix("share:"), onBack = close)
        page == "scan" || page == "scan:transfer" -> {
            val transfer = page == "scan:transfer"
            ScannerScreen(if (transfer) R.string.scan_hint_transfer else R.string.scan_hint,
                onFound = { close(); model.openLink(it, transfer) }, onBack = close)
        }
        else -> Scaffold(
            bottomBar = {
                ShortNavigationBar(containerColor = paneColor()) {
                    Tab.entries.forEachIndexed { i, t ->
                        ShortNavigationBarItem(
                            selected = tab == i,
                            onClick = { onTab(i) },
                            icon = {
                                Icon(
                                    when (t) {
                                        Tab.OVERVIEW -> budsIcon(model)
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
            val showLog = { open("log") }
            // Switching tabs: a short cross-fade (destinations of a navigation bar are not in a spatial order). No
            // scaling: the whole tab would be scaled while both tabs are composed, which stutters.
            val scheme = MaterialTheme.motionScheme
            AnimatedContent(tab, transitionSpec = { fadeIn(scheme.fastEffectsSpec()) togetherWith fadeOut(scheme.fastEffectsSpec()) },
                label = "tab") { current ->
                saved.SaveableStateProvider(Tab.entries[current].name) { when (Tab.entries[current]) {
                    Tab.OVERVIEW -> OverviewScreen(model, padding, onRequestPermission, onShowLog = showLog, onBattery = { open("battery") })
                    Tab.EQUALIZER -> EqualizerScreen(model, padding, onShowLog = showLog, onEdit = { open("eq:$it") },
                        onNew = { open("new:$it") }, onShare = { open("share:$it") }, onScan = { open("scan") },
                        onFindSound = { openTask("sound") }, onGallery = { open("gallery") })
                    Tab.SETTINGS -> SettingsScreen(model, padding, onShowLog = showLog, onOpen = { open("settings:${it.name}") },
                        onHearing = { openTask(if (it) "hearing:adjust" else "hearing") }, onFindSound = { openTask("sound") })
                } }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackTopBar(title: String, onBack: () -> Unit, scrollBehavior: androidx.compose.material3.TopAppBarScrollBehavior? = null) {
    TopAppBar(
        colors = barColors(),
        scrollBehavior = scrollBehavior,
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
