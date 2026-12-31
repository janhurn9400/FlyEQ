package io.github.janhurn9400.flyeq.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.BatteryStd
import androidx.compose.material.icons.rounded.CallToAction
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Feedback
import androidx.compose.material.icons.rounded.Hearing
import androidx.compose.material.icons.rounded.Laptop
import androidx.compose.material.icons.rounded.PlayCircle
import androidx.compose.material.icons.rounded.Science
import androidx.compose.material.icons.rounded.Smartphone
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.carousel.HorizontalUncontainedCarousel
import androidx.compose.material3.carousel.rememberCarouselState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.BuildConfig
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.CloneModels
import io.github.janhurn9400.flyeq.race.HeadsetColor
import io.github.janhurn9400.flyeq.race.HelpFinder
import io.github.janhurn9400.flyeq.race.HelpTopic
import io.github.janhurn9400.flyeq.race.IssueLink
import io.github.janhurn9400.flyeq.ui.model.CaseScene
import io.github.janhurn9400.flyeq.ui.model.GuideScene
import io.github.janhurn9400.flyeq.ui.model.Scene
import io.github.janhurn9400.flyeq.ui.model.ScenePicture
import io.github.janhurn9400.flyeq.ui.model.fadesAtEdges
import io.github.janhurn9400.flyeq.ui.share.PresetTheme
import io.github.janhurn9400.flyeq.ui.share.blobTime
import io.github.janhurn9400.flyeq.ui.share.drawBlobs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/**
 * "Help" for the Max V3 TB: the guides first, then what goes wrong with them, to find by one's own words or in the list. A
 * reference book: it needs no connection and sends nothing. Mirror of HelpView.swift. Pages: "help" and "help:<HelpTopic>".
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun HelpScreen(model: AppModel, onBack: () -> Unit, onOpen: (String) -> Unit) {
    val context = LocalContext.current
    val buds by model.buds.collectAsStateWithLifecycle()
    val color = rememberBudsColor(model) ?: HeadsetColor.SILVER
    var guide by rememberSaveable { mutableStateOf<HelpGuide?>(null) }
    var words by rememberSaveable { mutableStateOf("") }
    var searches by rememberSaveable { mutableStateOf(false) }
    // What the last search was about, for a report.
    var asked by rememberSaveable { mutableStateOf("") }
    // Back from what the search found: the card is ready for the next question.
    var found by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { if (found) { found = false; searches = false; words = "" } }
    val list = rememberLazyListState()
    // Opened, the card goes to the top: there it stays above the keyboard.
    LaunchedEffect(searches) { if (searches) { delay(120); list.animateScrollToItem(SEARCH) } }
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    // The bar only hears of scrolling by hand; the list also scrolls by itself here.
    LaunchedEffect(list) {
        snapshotFlow { if (list.firstVisibleItemIndex == 0) list.firstVisibleItemScrollOffset.toFloat() else 1000f }.collect { scroll.state.contentOffset = -it }
    }
    Scaffold(Modifier.nestedScroll(scroll.nestedScrollConnection), containerColor = Color.Transparent,
        topBar = { BackTopBar(stringResource(R.string.hp_help), onBack, scroll) }) { padding ->
        LazyColumn(state = list,
            contentPadding = PaddingValues(16.dp, padding.calculateTopPadding() + 4.dp, 16.dp, padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier.fillMaxSize().imePadding(),
        ) {
            item(key = "guides") { Titled(R.string.hp_steps) { GuideCards(color) { guide = it } } }
            item(key = "search") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Titled(R.string.hp_wrong) {
                        WrongCard(words, { words = it }, searches, { searches = it }) { asked = words.trim(); found = true; onOpen("help:${it.name}") }
                    }
                    Footer(stringResource(R.string.hp_only_tips))
                }
            }
            HelpGroup.entries.forEach { group ->
                item(key = group.name) {
                    Section(stringResource(group.title)) {
                        group.topics.forEach { t ->
                            ListItem(onClick = { onOpen("help:${t.name}") }, leadingContent = { Icon(t.icon, null) },
                                trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
                                colors = transparentItem()) { Text(stringResource(t.title)) }
                        }
                    }
                }
            }
            item(key = "outside") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Section(stringResource(R.string.hp_no_help)) {
                        ActionItem("AirReps Studio", Icons.AutoMirrored.Rounded.OpenInNew) { context.browse("$STUDIO_URL?tab=help") }
                        ActionItem(stringResource(R.string.hp_report), Icons.Rounded.Feedback) {
                            val name = CloneModels.model(model.myModel())?.name ?: model.shownChipName() ?: "–"
                            val firmware = if (buds.isReady) buds.chip?.firmware else model.currentProfile()?.firmware
                            context.browse(IssueLink.problem(words.trim().ifEmpty { asked }, name, firmware,
                                "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}), Android").url)
                        }
                    }
                    Footer(stringResource(R.string.hp_outside))
                }
            }
        }
    }
    guide?.let { HelpGuideSheet(it, color) { guide = null } }
}

/** The search card's place in the list. */
private const val SEARCH = 1

private fun android.content.Context.browse(url: String) { runCatching { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) } }

/** Like [Section], for what is not a group of rows. */
@Composable
private fun Titled(title: Int, content: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    Text(stringResource(title), Modifier.padding(start = 4.dp), style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary)
    content()
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ActionItem(title: String, icon: ImageVector, onClick: () -> Unit) =
    ListItem(onClick = onClick, leadingContent = { Icon(icon, null, tint = MaterialTheme.colorScheme.primary) }, colors = transparentItem()) {
        Text(title, color = MaterialTheme.colorScheme.primary)
    }

// MARK: - Guides

/** The guides in Material's carousel: each with its picture at rest, its name and what it can help with. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun GuideCards(color: HeadsetColor, onOpen: (HelpGuide) -> Unit) {
    val state = rememberCarouselState { HelpGuide.entries.size }
    val shape = MaterialTheme.shapes.extraLarge
    HorizontalUncontainedCarousel(state, itemWidth = 184.dp, itemSpacing = 8.dp, contentPadding = PaddingValues(horizontal = 16.dp),
        // Up to the edges of the page, beyond the list's own padding.
        modifier = Modifier.layout { measurable, constraints ->
            val more = 32.dp.roundToPx()
            val placed = measurable.measure(constraints.copy(minWidth = 0, maxWidth = constraints.maxWidth + more))
            layout(constraints.maxWidth, placed.height) { placed.place(-more / 2, 0) }
        }.fillMaxWidth()) { i ->
        val guide = HelpGuide.entries[i]
        Card(onClick = { onOpen(guide) }, Modifier.fillMaxWidth().height(256.dp).maskClip(shape), shape = shape,
            colors = CardDefaults.cardColors(containerColor = paneColor())) {
            Box(Modifier.fillMaxWidth().height(140.dp).fadesAtEdges { if (guide.isClose) 0.24f else 0f }, contentAlignment = Alignment.Center) { Still(guide, color) }
            Column(Modifier.padding(16.dp, 8.dp, 16.dp, 14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(stringResource(guide.title), style = MaterialTheme.typography.titleMedium, maxLines = 2)
                Text(stringResource(guide.purpose), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/** Close up it fills the card and runs over its edges; whole it stays inside. */
private val HelpGuide.isClose get() = this == HelpGuide.RESET || this == HelpGuide.PAIRING

@Composable
private fun Still(guide: HelpGuide, color: HeadsetColor) {
    val accent = MaterialTheme.colorScheme.primary
    @Composable fun whole(scene: Scene) = ScenePicture(Modifier.size(138.dp)) { scene }
    when (guide) {
        HelpGuide.RESTART -> whole(remember(color) { CaseScene(color, 0.8f, alone = 1f) })
        HelpGuide.FIT -> whole(remember(color) { GuideScene(color, slid = 1f) })
        HelpGuide.RESET, HelpGuide.PAIRING -> {
            val scene = remember(color) { GuideScene(color, near = 1f) }
            val light = lightColor()
            Box(Modifier.requiredSize(210.dp).offset(y = 14.dp)) {
                ScenePicture(Modifier.fillMaxSize()) { scene }
                Canvas(Modifier.fillMaxSize()) {
                    for (c in if (guide == HelpGuide.RESET) GuideScene.Control.entries else listOf(GuideScene.Control.BUTTON))
                        glow(c, scene.spot(c).let { Offset(it.x * size.width, it.y * size.height) }, light)
                }
            }
        }
        HelpGuide.RECONNECT -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(Icons.Rounded.Laptop, null, Modifier.size(46.dp))
            Icon(Icons.Rounded.SwapHoriz, null, tint = accent)
            Icon(Icons.Rounded.Smartphone, null, Modifier.size(42.dp))
        }
    }
}

// MARK: - What is wrong?

/**
 * A glowing card that opens up in its place, to write in it as large as in "Describe your sound". The topics that fit come
 * while typing. Mirror of WrongView.swift.
 */
@Composable
private fun WrongCard(words: String, onWords: (String) -> Unit, isOpen: Boolean, onOpen: (Boolean) -> Unit, onPick: (HelpTopic) -> Unit) {
    val motion = MaterialTheme.motionScheme
    val haptics = LocalHapticFeedback.current
    val keyboard = LocalFocusManager.current
    val examples = listOf(stringResource(R.string.hp_ex_1), stringResource(R.string.hp_ex_2), stringResource(R.string.hp_ex_3))
    val typed = words.trim()
    var fits by remember { mutableStateOf(emptyList<HelpTopic>()) }
    var nothing by remember { mutableStateOf(false) }
    // Once the fingers rest: the suggestions do not flicker with every letter. "Nothing" waits longer, one word says little yet.
    LaunchedEffect(typed) {
        if (typed.length < 3) { fits = emptyList(); nothing = false; withContext(Dispatchers.Default) { HelpFinder.prepare() }; return@LaunchedEffect }
        delay(250)
        fits = withContext(Dispatchers.Default) { HelpFinder.find(typed, 3) }
        if (fits.isEmpty()) delay(700)
        nothing = fits.isEmpty()
    }
    var field by remember { mutableStateOf(TextFieldValue(words, TextRange(words.length))) }
    fun write(text: String) { field = TextFieldValue(text, TextRange(text.length)); onWords(text) }
    val corner by animateDpAsState(if (isOpen) 32.dp else 28.dp, motion.defaultSpatialSpec(), label = "corner")
    val focus = remember { FocusRequester() }
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(corner)).clickable(remember { MutableInteractionSource() }, null, role = if (isOpen) null else Role.Button) {
        if (isOpen) focus.requestFocus() else { haptics.performHapticFeedback(HapticFeedbackType.ContextClick); onOpen(true) }
    }) {
        Aura(PresetTheme.all[0], Modifier.matchParentSize())
        Column(Modifier.fillMaxWidth().animateContentSize(motion.defaultSpatialSpec()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(20.dp)) {
            AnimatedContent(isOpen, label = "composer", transitionSpec = { fadeThrough(motion) }) { open ->
                if (!open) Text(stringResource(R.string.hp_own_words), style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.Bold))
                else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    LaunchedEffect(Unit) { if (field.text.isEmpty()) focus.requestFocus() }
                    val typing = rememberLiveType()
                    val ink = MaterialTheme.colorScheme.onSurface
                    val style = MaterialTheme.typography.headlineLarge.copy(fontWeight = FontWeight.Bold)
                    BasicTextField(field, { typing.changed(field.text, it.text); field = it; onWords(it.text) }, Modifier.weight(1f).focusRequester(focus),
                        textStyle = style.copy(color = Color.Transparent), onTextLayout = { typing.layout = it },
                        cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                        decorationBox = { inner ->
                            if (field.text.isEmpty()) Text(stringResource(R.string.hp_wrong), style = style, color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))
                            // The field's own letters are invisible; they are drawn here so new ones can ease in.
                            Box(Modifier.drawBehind { typing.draw(this, ink) }) { inner() }
                        })
                    FilledTonalIconButton(onClick = { keyboard.clearFocus(); write(""); onOpen(false) }) { Icon(Icons.Rounded.Close, stringResource(R.string.close)) }
                }
            }
            // 0 examples, 1 suggestions, 2 nothing fits, 3 just begun
            val state = if (typed.isEmpty()) 0 else if (fits.isNotEmpty()) 1 else if (nothing) 2 else 3
            AnimatedContent(state, label = "answer", transitionSpec = { fadeThrough(motion) }) { s ->
                when (s) {
                    0 -> ExampleCarousel(examples, if (isOpen) ({ write(it); keyboard.clearFocus() }) else null)
                    1 -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(stringResource(R.string.hp_fits), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        fits.forEach { t -> key(t) { Fit(t) { haptics.performHapticFeedback(HapticFeedbackType.ContextClick); keyboard.clearFocus(); onPick(t) } } }
                    }
                    2 -> Text(stringResource(R.string.hp_nothing), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    else -> Spacer(Modifier.height(28.dp))
                }
            }
        }
    }
}

@Composable
private fun Fit(topic: HelpTopic, onClick: () -> Unit) {
    // Each eases in, also when it takes another one's place while typing.
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { shown = true }
    AnimatedVisibility(shown, enter = expandIn()) {
        Surface(onClick, Modifier.fillMaxWidth(), shape = cardShape, color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.72f)) {
            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Icon(topic.icon, null, tint = MaterialTheme.colorScheme.primary)
                Text(stringResource(topic.title), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/** The aura inside a card, calm enough for text on it. */
@Composable
private fun Aura(theme: PresetTheme, modifier: Modifier) {
    val dark = isAppDark()
    val t = if (reduceMotion()) 0.0 else blobTime()
    Canvas(modifier) {
        drawBlobs(theme, t, dark)
        drawRect(if (dark) Color.Black.copy(alpha = 0.35f) else Color.White.copy(alpha = 0.45f))
    }
}

// MARK: - One topic

/** What can be done about one topic, each with where it comes from. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HelpTopicScreen(model: AppModel, topic: HelpTopic, onBack: () -> Unit, onOpen: (String) -> Unit) {
    val context = LocalContext.current
    val color = rememberBudsColor(model) ?: HeadsetColor.SILVER
    var guide by rememberSaveable { mutableStateOf<HelpGuide?>(null) }
    var compares by rememberSaveable { mutableStateOf(false) }
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    Scaffold(Modifier.nestedScroll(scroll.nestedScrollConnection), containerColor = Color.Transparent,
        topBar = { BackTopBar(stringResource(topic.title), onBack, scroll) }) { padding ->
        LazyColumn(
            contentPadding = PaddingValues(16.dp, padding.calculateTopPadding() + 4.dp, 16.dp, padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            items(topic.tips.size) { i ->
                val tip = topic.tips[i]
                Section(null) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(stringResource(tip.text), style = MaterialTheme.typography.bodyLarge)
                        HelpOriginLabel(tip.origin)
                    }
                    when (val a = tip.action) {
                        is HelpTip.Action.Guide -> ActionItem(stringResource(a.guide.title), Icons.Rounded.PlayCircle) { guide = a.guide }
                        HelpTip.Action.Compare -> ActionItem(stringResource(R.string.hs_title), Icons.Rounded.Hearing) { compares = true }
                        HelpTip.Action.Describe -> ActionItem(stringResource(R.string.describe_sound_title), Icons.Rounded.AutoAwesome) {
                            model.newCustom()?.let { onOpen("eq:$it"); onOpen("describe:$it") }
                        }
                        is HelpTip.Action.Page -> when (a.page) {
                            "battery" -> ActionItem(stringResource(R.string.section_battery), Icons.Rounded.BatteryStd) { onOpen(a.page) }
                            "settings:POPUP" -> ActionItem(stringResource(R.string.popup_title), Icons.Rounded.CallToAction) { onOpen(a.page) }
                            else -> ActionItem(stringResource(R.string.advanced_settings), Icons.Rounded.Science) { onOpen(a.page) }
                        }
                        is HelpTip.Action.Studio -> ActionItem(stringResource(R.string.hp_studio), Icons.AutoMirrored.Rounded.OpenInNew) { context.browse(STUDIO_URL + a.page) }
                        null -> {}
                    }
                }
            }
            item { Footer(stringResource(R.string.hp_end)) }
        }
    }
    guide?.let { HelpGuideSheet(it, color) { guide = null } }
    if (compares) SidesSheet(model, color) { compares = false }
}
