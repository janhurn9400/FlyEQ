package io.github.janhurn9400.flyeq.ui

import androidx.compose.ui.platform.LocalDensity
import androidx.compose.material3.adaptive.layout.ListDetailPaneScaffold
import androidx.compose.material3.adaptive.layout.AnimatedPane
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfoV2
import androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi
import androidx.compose.foundation.background
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.activity.compose.BackHandler
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.Dp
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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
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
import io.github.janhurn9400.flyeq.ui.model.LocalModelStage
import io.github.janhurn9400.flyeq.ui.model.StagedModel
import io.github.janhurn9400.flyeq.ui.model.behind
import io.github.janhurn9400.flyeq.ui.model.rememberModelStage

private enum class Tab(val title: Int) { OVERVIEW(R.string.tab_overview), EQUALIZER(R.string.tab_equalizer), SETTINGS(R.string.tab_settings) }

/**
 * Room for two columns side by side: tablets and unfolded foldables, in both directions (each column stays as wide as
 * a phone). A phone in landscape is too low for it.
 */
internal fun isWide(width: Dp, height: Dp) = width >= 640.dp && height >= 480.dp

/** In the wide layout these pages take the whole window; every other page opens in the right column. */
private fun fillsWindow(page: String, tabletop: Boolean) = page.startsWith("describe:") || page.startsWith("share:") || page.startsWith("scan") ||
    // On the table the editor shows its curve in the upper half and the controls in the lower one.
    (tabletop && page.startsWith("eq:"))

/**
 * Three tabs like the iPhone app (overview, equalizer, settings); the debug log opens over them.
 *
 * Tablets and unfolded foldables (as on the iPad and iPhone Duo): the overview stays on the left, equalizer or settings
 * and the pages they open are on the right, split at the fold. Half open on the table the overview is above the fold and
 * everything else below it. The panes are Material's own ([ListDetailPaneScaffold]), see [FoldLayout].
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class, ExperimentalMaterial3AdaptiveApi::class)
@Composable
fun HomeScreen(model: AppModel, onRequestPermission: () -> Unit, initialTask: String? = null) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val snackbar = remember { SnackbarHostState() }
    val undoHost = remember { SnackbarHostState() }
    val error by model.error.collectAsStateWithLifecycle()
    val undo by model.undoOffer.collectAsStateWithLifecycle()
    val undoLabel = stringResource(R.string.undo)
    val connection by model.connection.collectAsStateWithLifecycle()
    ListenForNewEarbuds(connection)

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
    // The pages over the tabs, as a back stack: "home", "log", "eq:<id>" (the editor), "share:<id>", "settings:<SettingsPage>", "hearing", "hearing:adjust", "sound", "scan", "scan:transfer", "headcolor", "bassfix", "bassfix:log", "help", "help:<HelpTopic>".
    val stack = rememberSaveable(saver = listSaver({ it.toList() }, { it.toMutableStateList() })) { mutableStateListOf(HOME).apply { if (initialTask?.startsWith("page:") == true) add(initialTask.removePrefix("page:")) } }
    // Pages turn into cards only along the back gesture (as the system does between screens), not when a button
    // opens or closes them.
    var backGesture by remember { mutableStateOf(false) }
    val dispatcher = androidx.navigationevent.compose.LocalNavigationEventDispatcherOwner.current?.navigationEventDispatcher
    LaunchedEffect(dispatcher) {
        dispatcher?.transitionState?.collect { if (it is androidx.navigationevent.NavigationEventTransitionState.InProgress) backGesture = true }
    }
    fun open(page: String) {
        if (page.startsWith("describe:")) model.describeDraft = null
        backGesture = false; stack.add(page)
    }
    // From the left column, which stays in reach while its page is open on the right.
    fun openOnce(page: String) { if (stack.last() != page) open(page) }
    fun pop() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    // The system's back (gesture or button): always the card animation. A quick flick reaches NavDisplay without
    // gesture progress and would otherwise get the plain pop (a short slide and fade), so the card plays by itself.
    fun systemBack() { backGesture = true; pop() }
    fun close() { backGesture = false; pop() }
    // The tabs keep their scroll position (and that of each tab when switching) while a page is open over them.
    val saved = rememberSaveableStateHolder()
    // The hearing test and Find my sound open as a sheet over the app: "hearing", "hearing:adjust" or "sound".
    var task by rememberSaveable { mutableStateOf(initialTask.takeIf { it != DESCRIBE && it?.startsWith("page:") != true }) }
    // From the setup: a new EQ on the tuning that plays now, with "Describe your sound" open over its editor.
    var describes by rememberSaveable { mutableStateOf(initialTask == DESCRIBE) }
    LaunchedEffect(Unit) {
        if (!describes) return@LaunchedEffect
        describes = false
        tab = Tab.EQUALIZER.ordinal
        model.newCustom()?.let { open("eq:$it"); open("describe:$it") }
    }
    // An editor that left the stack: a new EQ nobody touched goes with it. By the stack, not when the page leaves the
    // screen: folding the device or "Describe your sound" over it does that too.
    LaunchedEffect(Unit) {
        var open = emptyList<String>()
        androidx.compose.runtime.snapshotFlow { stack.filter { it.startsWith("eq:") } }.collect { now ->
            (open - now.toSet()).forEach { model.discardUntouchedDraft(it.removePrefix("eq:")) }
            open = now
        }
    }
    val scheme = MaterialTheme.motionScheme
    val distance = sharedAxisDistance()

    val info = currentWindowAdaptiveInfoV2()
    val density = LocalDensity.current

    val stage = rememberModelStage()
    Box(Modifier.fillMaxSize()) {
    BoxWithConstraints(Modifier.fillMaxSize().behind(stage)) {
        // States: open pages are kept as they were made, so what they read must reach them later too (device folded
        // or unfolded).
        val fold by rememberUpdatedState(foldLayout(info, maxWidth, maxHeight, density))
        val wide = fold.twoPanes
        CompositionLocalProvider(LocalFoldLayout provides fold, LocalModelStage provides stage) {
        ListDetailPaneScaffold(
            directive = fold.directive(info),
            value = fold.panes,
            listPane = {
                AnimatedPane(Modifier.preferredWidth(0.5f)) {
                    Box(Modifier.fillMaxSize().background(LocalPageColor.current)
                        .consumeWindowInsets(WindowInsets.safeDrawing.only(if (fold.tabletop) WindowInsetsSides.Bottom else WindowInsetsSides.End))) {
                        // There is no Scaffold around it that would set the text colour.
                        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onBackground) {
                            saved.SaveableStateProvider("wide-overview") {
                                OverviewScreen(model, PaddingValues(), onRequestPermission, onBattery = { openOnce("battery") },
                                    onExperimental = { openOnce("settings:ADVANCED") },
                                    bottomInset = if (fold.tabletop) 0.dp else WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding())
                            }
                        }
                    }
                }
            },
            detailPane = {
        AnimatedPane(Modifier.preferredWidth(0.5f).preferredHeight(fold.second)) {
        // clip: a page that slides in or out never moves over the other pane.
        SharedTransitionLayout(Modifier.fillMaxSize().then(
            if (wide) Modifier.clipToBounds().consumeWindowInsets(WindowInsets.safeDrawing.only(if (fold.tabletop) WindowInsetsSides.Top else WindowInsetsSides.Start))
            else Modifier)) {
            CompositionLocalProvider(LocalSharedTransition provides this) {
                NavDisplay(
                    backStack = if (wide) stack.filterNot { fillsWindow(it, fold.tabletop) } else stack,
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
                            // The camera fades through.
                            page.startsWith("scan") ->
                                NavDisplay.transitionSpec { fadeThrough(scheme) } + NavDisplay.popTransitionSpec { fadeThrough(scheme) }
                            else -> emptyMap()
                        }
                        NavEntry(page, metadata = metadata) {
                            CompositionLocalProvider(LocalPageAnimation provides androidx.navigation3.ui.LocalNavAnimatedContentScope.current,
                                LocalBackGesture provides backGesture) {
                            // Every page stands on its own background, so it moves as a
                            // whole in transitions and along the back gesture.
                            Box(Modifier.fillMaxSize().backGestureCard().background(LocalPageColor.current)) {
                                Page(page, model, onRequestPermission, saved, tab, { tab = it }, ::open, ::close, { task = it }, wide)
                            }
                            }
                        }
                    },
                )
            }
        }
        }
            },
        )
        // Wide layout: the pages that need the whole window lie over both columns.
        val cover = if (wide) stack.lastOrNull()?.takeIf { fillsWindow(it, fold.tabletop) } else null
        AnimatedContent(cover, Modifier.fillMaxSize(), transitionSpec = { fadeThrough(scheme) }, label = "cover") { page ->
            if (page == null) Box(Modifier.fillMaxSize())
            // pointerInput: nothing under the page can be tapped through it.
            else Box(Modifier.fillMaxSize().background(LocalPageColor.current).pointerInput(Unit) {}) {
                BackHandler(enabled = page == cover) { close() }
                Page(page, model, onRequestPermission, saved, tab, { tab = it }, ::open, ::close, { task = it }, wide)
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
        // Not over the hearing test or Find my sound.
        if (task == null) WelcomeSheet(model, ::openOnce)
        Column(
            Modifier.align(Alignment.BottomEnd).width(if (fold.kind == FoldLayout.Kind.COLUMNS) fold.second else maxWidth).navigationBarsPadding().padding(bottom = if (stack.size == 1) 72.dp else 8.dp),
        ) {
            SnackbarHost(undoHost)
            SnackbarHost(snackbar)
        }
        }
    }
    // A model taken from the overview, over the blurred page.
    BoxWithConstraints(Modifier.fillMaxSize()) {
        CompositionLocalProvider(LocalFoldLayout provides foldLayout(info, maxWidth, maxHeight, density)) { StagedModel(stage) }
    }
    }
}

private const val HOME = "home"
private const val DESCRIBE = "describe"

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Page(
    page: String, model: AppModel, onRequestPermission: () -> Unit, saved: SaveableStateHolder,
    tab: Int, onTab: (Int) -> Unit, open: (String) -> Unit, close: () -> Unit, openTask: (String) -> Unit, wide: Boolean,
) {
    when {
        page == "log" -> LogScreen(model, onBack = close)
        page == "help" -> HelpScreen(model, onBack = close, onOpen = open)
        page.startsWith("help:") -> HelpTopicScreen(model, io.github.janhurn9400.flyeq.race.HelpTopic.valueOf(page.removePrefix("help:")), onBack = close, onOpen = open)
        page == "battery" -> BatteryScreen(model, onBack = close)
        page == "gallery" -> io.github.janhurn9400.flyeq.ui.share.GalleryScreen(model, onBack = close, onFindSound = { openTask("sound") })
        page.startsWith("settings:") -> SettingsPageScreen(model,
            // A page an older version left open may be gone.
            SettingsPage.entries.firstOrNull { it.name == page.removePrefix("settings:") } ?: SettingsPage.ABOUT, onBack = close,
            onScanTransfer = { open("scan:transfer") }, onOpen = open)
        page == "headcolor" || page.startsWith("bassfix") -> ExperimentalPageScreen(model, page, onBack = close, onOpen = open)
        page.startsWith("describe:") -> DescribeScreen(model, page.split(':')[1], onBack = close,
            rewording = page.split(':').getOrNull(2),
            // A wish on another base became a new EQ: its editor takes the place of the old one's.
            onCreated = { close(); close(); open("eq:$it") })
        page.startsWith("eq:") ->
            EQEditorScreen(model, page.substringAfter(':'), onBack = close, onShare = { open("share:$it") },
                onFindSound = { openTask("sound") }, onDescribe = { eq, change -> open(listOfNotNull("describe", eq, change?.id).joinToString(":")) })
        page.startsWith("share:") -> ShareScreen(model, page.removePrefix("share:"), onBack = close)
        page == "scan" || page == "scan:transfer" -> {
            val transfer = page == "scan:transfer"
            ScannerScreen(if (transfer) R.string.scan_hint_transfer else R.string.scan_hint,
                onFound = { close(); model.openLink(it, transfer) }, onBack = close)
        }
        else -> {
        // Side by side the overview is always there, so its tab goes (and comes back when folded).
        val nearby = nearbyEarbuds()
        val nearbyTitle = stringResource(R.string.ne_title)
        val shown = if (wide && tab == Tab.OVERVIEW.ordinal) Tab.EQUALIZER.ordinal else tab
        Scaffold(
            bottomBar = {
                ShortNavigationBar(containerColor = paneColor()) {
                    Tab.entries.forEachIndexed { i, t ->
                        if (!wide || t != Tab.OVERVIEW) ShortNavigationBarItem(
                            selected = shown == i,
                            onClick = { onTab(i) },
                            icon = {
                                // New earbuds nearby are offered on the overview; nothing comes up over another tab.
                                BadgedBox({ if (t == Tab.OVERVIEW && shown != i && nearby != null) Badge(Modifier.semantics { contentDescription = nearbyTitle }) }) {
                                    Icon(
                                        when (t) {
                                            Tab.OVERVIEW -> budsIcon(model)
                                            Tab.EQUALIZER -> Icons.Rounded.Equalizer
                                            Tab.SETTINGS -> Icons.Rounded.Settings
                                        },
                                        contentDescription = null,
                                    )
                                }
                            },
                            label = { Text(stringResource(t.title)) },
                        )
                    }
                }
            },
        ) { padding ->
            // Switching tabs: a short cross-fade (destinations of a navigation bar are not in a spatial order). No
            // scaling: the whole tab would be scaled while both tabs are composed, which stutters.
            val scheme = MaterialTheme.motionScheme
            AnimatedContent(shown, transitionSpec = { fadeIn(scheme.fastEffectsSpec()) togetherWith fadeOut(scheme.fastEffectsSpec()) },
                label = "tab") { current ->
                saved.SaveableStateProvider(Tab.entries[current].name) { when (Tab.entries[current]) {
                    Tab.OVERVIEW -> OverviewScreen(model, padding, onRequestPermission, onBattery = { open("battery") },
                        onExperimental = { open("settings:ADVANCED") })
                    Tab.EQUALIZER -> EqualizerScreen(model, padding, onEdit = { open("eq:$it") },
                        onNew = { open("eq:$it") }, onShare = { open("share:$it") }, onScan = { open("scan") },
                        onFindSound = { openTask("sound") }, onGallery = { open("gallery") })
                    Tab.SETTINGS -> SettingsScreen(model, padding, onShowLog = { open("log") }, onHelp = { open("help") }, onOpen = { open("settings:${it.name}") },
                        onHearing = { openTask(if (it) "hearing:adjust" else "hearing") }, onFindSound = { openTask("sound") })
                } }
            }
        }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackTopBar(title: String, onBack: () -> Unit, scrollBehavior: androidx.compose.material3.TopAppBarScrollBehavior? = null,
               actions: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit = {}) {
    TopAppBar(
        scrollBehavior = scrollBehavior,
        title = { Text(title) },
        actions = actions,
        navigationIcon = {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = stringResource(R.string.back))
            }
        },
    )
}
