package io.github.janhurn9400.flyeq.ui

import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.ui.semantics.semantics
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.DragHandle
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Error
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Verified
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalToggleButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.BlindConfirmation
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.PEQFit
import io.github.janhurn9400.flyeq.race.PreferenceSearch
import io.github.janhurn9400.flyeq.race.SoundAxes
import io.github.janhurn9400.flyeq.race.ToneEQ
import kotlinx.coroutines.delay
import kotlin.random.Random

/**
 * "Find my sound": the user's own music plays, the app plays two variants of the factory tuning that plays now (A and
 * B, equally loud, sides random) and asks which sounds better. [PreferenceSearch] picks the pairs; the result is a
 * basic-mode EQ on that factory tuning. The hearing compensation stays on top. Everything is sent live (`0x0E03`,
 * approved); cancel or discard plays what played before. Mirror of FlyEQ/Sources/SoundFinder.
 */
class SoundFinderRunner(private val model: AppModel) {
    enum class Phase { INTRO, RUNNING, RESULT }
    enum class Side { A, B }

    val base: EQPreset = model.hearingTestBase()
    var phase by mutableStateOf(Phase.INTRO); private set
    var search by mutableStateOf(PreferenceSearch(List(PreferenceSearch.MAX_COMPARISONS) { Random.nextBoolean() })); private set
    var playing by mutableStateOf<Side?>(null); private set
    var heard by mutableStateOf(emptySet<Side>()); private set
    var tone by mutableStateOf(listOf(0.0, 0.0, 0.0)); private set
    var comparing by mutableStateOf(false); private set
    /** The blind final check (found sound against the factory tuning), after the search when it found a preference. */
    var confirmation by mutableStateOf<BlindConfirmation?>(null); private set
    private var previous: AppModel.Choice? = null

    val canAnswer get() = heard.size == 2
    /** The blind final check is playing: found sound against factory tuning. */
    val isFinal get() = confirmation?.isFinished == false
    private val answered get() = search.answered + (confirmation?.round ?: 0)
    val comparison get() = answered + 1
    /** Upper bound, the final check included (it only runs when the search found a preference). */
    val maxComparisons get() = answered + (confirmation?.remainingAtMost ?: (search.remainingAtMost + BlindConfirmation.ROUNDS))
    val progress get() = answered.toFloat() / maxOf(maxComparisons, 1)
    val isCheck get() = !isFinal && search.current?.isCheck == true
    /** The control the current pair is about (0 bass, 1 mids, 2 treble): the passage should have it. */
    val axis get() = if (isFinal) null else search.current?.axis
    /** "Hard to hear right now" is still possible for this pair (once per control, not for the checks). */
    val canSkip get() = !isFinal && search.canSkip
    /** How the blind final check ended; null when it did not run. */
    val verdict get() = confirmation?.verdict
    val isFlat get() = tone.all { it == 0.0 }
    val hadInconsistency get() = search.checks.contains(false)

    fun start() {
        if (phase != Phase.INTRO || model.isBusyWithEarbuds()) return
        previous = model.choice(model.buds.value)
        phase = Phase.RUNNING
        play(Side.A)
    }

    fun play(side: Side) {
        val check = confirmation
        if (check != null && isFinal) {
            playing = side
            heard = heard + side
            val flat = listOf(0.0, 0.0, 0.0)
            val (tf, tb) = trims(search.tone, flat)
            val found = (side == Side.A) == check.currentFoundOnA
            model.previewSound(if (found) search.tone else flat, base, if (found) tf else tb, other = if (found) flat to tb else search.tone to tf)
            return
        }
        val pair = search.current ?: return
        playing = side
        heard = heard + side
        val (ta, tb) = trims(pair.first, pair.second)
        val isFirst = (side == Side.A) == !pair.swapped
        model.previewSound(if (isFirst) pair.first else pair.second, base, if (isFirst) ta else tb,
            other = if (isFirst) pair.second to tb else pair.first to ta)
    }

    /** The answer for the current pair; null: no difference. */
    fun choose(side: Side?) {
        if (!canAnswer) return
        val check = confirmation
        if (check != null && isFinal) {
            val choice = when (side) {
                null -> BlindConfirmation.Choice.SAME
                else -> if ((side == Side.A) == check.currentFoundOnA) BlindConfirmation.Choice.FOUND else BlindConfirmation.Choice.FACTORY
            }
            confirmation = check.copy().also { it.answer(choice) }
            return next()
        }
        val pair = search.current ?: return
        val choice = when (side) {
            null -> PreferenceSearch.Choice.SAME
            else -> if ((side == Side.A) == !pair.swapped) PreferenceSearch.Choice.FIRST else PreferenceSearch.Choice.SECOND
        }
        search = search.copy().also { it.answer(choice) }
        next()
    }

    /** The passage playing does not show this control: the pair comes again later. Needs no listening first. */
    fun skip() {
        if (search.current == null || !canSkip) return
        search = search.copy().also { it.answer(PreferenceSearch.Choice.SKIP) }
        next()
    }

    fun back() {
        val check = confirmation
        when {
            check != null && check.round > 0 -> confirmation = check.copy().also { it.undo() }
            check != null -> { confirmation = null; search = search.undone() }
            search.answered == 0 -> return
            else -> search = search.undone()
        }
        phase = Phase.RUNNING
        next()
    }

    private fun next() {
        heard = emptySet()
        playing = null
        if (search.isFinished && confirmation == null && search.tone.any { it != 0.0 }) {
            // A preference was found: confirm it blind against the factory tuning before the result.
            confirmation = BlindConfirmation(List(BlindConfirmation.ROUNDS) { Random.nextBoolean() })
        }
        if (search.isFinished && !isFinal) {
            tone = search.tone
            comparing = false
            phase = Phase.RESULT
            playResult()
        } else {
            play(Side.A)
        }
    }

    fun adjust(t: List<Double>) {
        tone = t.map { it.coerceIn(ToneEQ.MIN, ToneEQ.MAX) }
        comparing = false
        playResult()
    }

    fun compare(factory: Boolean) {
        comparing = factory
        playResult()
    }

    private fun playResult() {
        val flat = listOf(0.0, 0.0, 0.0)
        val (ta, tb) = trims(tone, flat)
        model.previewSound(if (comparing) flat else tone, base, if (comparing) tb else ta, other = if (comparing) tone to ta else flat to tb)
    }

    fun save() { model.addFoundEQ(tone, base, chosen = search.tone) }

    /** Cancel or discard: what played before. */
    fun cancel() {
        if (phase == Phase.INTRO) return // nothing played yet, a preview elsewhere goes on
        model.endPreview()
        model.restore(previous)
    }

    private fun trims(a: List<Double>, b: List<Double>): Pair<Double, Double> =
        PreferenceSearch.levelTrims(AirohaPEQ.responseDB(SoundAxes.bands(a), PEQFit.grid),
            AirohaPEQ.responseDB(SoundAxes.bands(b), PEQFit.grid))
}

/** Keeps the search across rotation, like the hearing test. */
class SoundFinderHolder : ViewModel() {
    var runner: SoundFinderRunner? = null
    override fun onCleared() { runner?.cancel() }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SoundFinderScreen(model: AppModel, sheet: SheetClose = SheetClose(), onBack: () -> Unit) {
    val activity = LocalActivity.current
    val holder: SoundFinderHolder = viewModel()
    val finder = holder.runner ?: SoundFinderRunner(model).also { holder.runner = it }
    var closed by remember { mutableStateOf(false) }
    fun close(cancel: Boolean) {
        if (cancel) finder.cancel()
        closed = true
        holder.runner = null
        onBack()
    }
    DisposableEffect(Unit) {
        onDispose { if (!closed && activity?.isChangingConfigurations != true) { finder.cancel(); holder.runner = null } }
    }
    // Back (gesture or arrow): at the start it just closes. Later it asks first (stop the comparisons, or save the
    // result); the gesture then shows no preview, the page stays.
    var confirm by remember { mutableStateOf(false) }
    // With the list full: pick an EQ to delete first, the result stays until then.
    val makeRoom = rememberMakeRoom(model)
    val save = { makeRoom { finder.save(); close(cancel = false) } }
    fun requestClose() { if (finder.phase == SoundFinderRunner.Phase.INTRO) close(cancel = true) else confirm = true }
    BackHandler(enabled = finder.phase != SoundFinderRunner.Phase.INTRO) { requestClose() }
    // The sheet closes on a swipe at the start; later it springs back and asks (stop, or save the result).
    sheet.allowed = finder.phase == SoundFinderRunner.Phase.INTRO
    sheet.onAttempt = { confirm = true }
    if (confirm && finder.phase == SoundFinderRunner.Phase.RUNNING) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text(stringResource(R.string.sound_finder_stop_title)) },
            text = { Text(stringResource(R.string.answers_lost)) },
            confirmButton = {
                TextButton(onClick = { confirm = false; close(cancel = true) },
                    colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                    Text(stringResource(R.string.stop))
                }
            },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(R.string.hearing_continue)) } },
        )
    } else if (confirm && finder.phase == SoundFinderRunner.Phase.RESULT) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text(stringResource(R.string.sound_finder_save_title)) },
            text = { Text(stringResource(R.string.sound_finder_save_text)) },
            confirmButton = {
                Row {
                    TextButton(onClick = { confirm = false; close(cancel = true) },
                        colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                        Text(stringResource(R.string.hearing_discard))
                    }
                    TextButton(onClick = { confirm = false; save() }) {
                        Text(stringResource(R.string.sound_finder_save))
                    }
                }
            },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(R.string.keep_editing)) } },
        )
    }

    // The bar lifts (takes the pane colour) once the page scrolls under it.
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    // The sheet's own colour, so page and drag handle read as one pane.
    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.surfaceContainerLow) {
        Column(Modifier.fillMaxSize().nestedScroll(scroll.nestedScrollConnection)) {
        TopAppBar(
            scrollBehavior = scroll,
            windowInsets = androidx.compose.foundation.layout.WindowInsets(0),
            colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
            title = { Text(stringResource(R.string.sound_finder_title)) },
            navigationIcon = {
                IconButton(onClick = ::requestClose) {
                    Icon(Icons.Rounded.Close, stringResource(R.string.close))
                }
            },
        )
        // Intro, comparisons and result follow each other on the shared X axis.
        val motion = MaterialTheme.motionScheme
        val distance = sharedAxisDistance()
        AnimatedContent(finder.phase, label = "soundFinder", transitionSpec = {
            sharedAxisX(motion, distance, forward = targetState.ordinal > initialState.ordinal)
        }) { phase ->
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp)
                    .padding(bottom = 24.dp).navigationBarsPadding(),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                when (phase) {
                    SoundFinderRunner.Phase.INTRO -> Intro(model, finder)
                    SoundFinderRunner.Phase.RUNNING -> Comparisons(model, finder)
                    SoundFinderRunner.Phase.RESULT -> Result(model, finder, onSave = save,
                        onDiscard = { close(cancel = true) })
                }
            }
        }
    } }
}

@Composable
private fun Intro(model: AppModel, finder: SoundFinderRunner) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val curves by model.stockCurves.collectAsStateWithLifecycle()
    var playing by remember { mutableStateOf(model.isMusicPlaying()) }
    var busy by remember { mutableStateOf(model.isBusyWithEarbuds()) }
    LaunchedEffect(Unit) { while (true) { playing = model.isMusicPlaying(); busy = model.isBusyWithEarbuds(); delay(500) } }
    val usable = model.canUseHearing(buds) && curves[finder.base] != null
    val hearing by model.hearing.collectAsStateWithLifecycle()

    Icon(Icons.Rounded.LibraryMusic, null, Modifier.size(44.dp), tint = MaterialTheme.colorScheme.primary)
    Text(stringResource(R.string.sound_finder_intro_title), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
    Text(stringResource(R.string.sound_finder_intro_text), style = MaterialTheme.typography.bodyLarge)
    Bullet(stringResource(R.string.sound_finder_bullet_axes, model.presetName(finder.base, buds)))
    Bullet(stringResource(R.string.sound_finder_bullet_level))
    Bullet(stringResource(R.string.sound_finder_bullet_switch))
    Bullet(stringResource(R.string.sound_finder_bullet_checks))
    if (hearing?.enabled == true) Bullet(stringResource(R.string.sound_finder_bullet_hearing))
    if (!AppModel.canWrite(buds)) Check(false, stringResource(R.string.hearing_check_connect))
    else if (!usable) Check(false, stringResource(R.string.hearing_check_chip))
    else if (busy) Check(false, stringResource(R.string.earbuds_busy))
    Check(playing, stringResource(if (playing) R.string.sound_finder_music_ok else R.string.sound_finder_music))
    AnimatedVisibility(!playing) {
        MusicAppButton { app, onClick ->
            OutlinedButton(onClick = onClick) {
                Icon(Icons.Rounded.MusicNote, null, Modifier.size(18.dp))
                Text(app?.let { stringResource(R.string.open_music_app_named, it.name) } ?: stringResource(R.string.open_music_app),
                    Modifier.padding(start = 8.dp))
            }
        }
    }
    // The page's main action: full width and taller, like the start of a test on iOS.
    Button(onClick = finder::start, enabled = usable && !busy, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)) {
        Icon(Icons.Rounded.PlayArrow, null)
        Text(stringResource(R.string.hearing_start), Modifier.padding(start = 8.dp))
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Comparisons(model: AppModel, finder: SoundFinderRunner) {
    val haptics = LocalHapticFeedback.current
    var playing by remember { mutableStateOf(true) }
    LaunchedEffect(Unit) { while (true) { playing = model.isMusicPlaying(); delay(1000) } }

    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(stringResource(when { finder.isFinal -> R.string.sound_finder_final; finder.isCheck -> R.string.sound_finder_check
            else -> R.string.sound_finder_question }),
            style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        Text(stringResource(R.string.sound_finder_progress, finder.comparison, finder.maxComparisons),
            style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    LinearWavyProgressIndicator(progress = { finder.progress }, modifier = Modifier.fillMaxWidth())
    // Blind: which side is which stays hidden until the result.
    if (finder.isFinal) Text(stringResource(R.string.sound_finder_final_text),
        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    finder.axis?.let { axis ->
        // What to listen for, and the kind of passage that has it (blind: not which side has more).
        Text(stringResource(when (axis) { 0 -> R.string.sound_finder_listen_bass; 1 -> R.string.sound_finder_listen_vocals
            else -> R.string.sound_finder_listen_treble }),
            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }

    // Each new pair fades through in place.
    val motion = MaterialTheme.motionScheme
    AnimatedContent(finder.comparison, label = "pair", transitionSpec = { fadeThrough(motion) }) { _ ->
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            SoundFinderRunner.Side.entries.forEach { side ->
                SideCard(side, finder.playing == side, side in finder.heard, Modifier.weight(1f)) {
                    haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    finder.play(side)
                }
            }
        }
    }
    Text(stringResource(if (finder.canAnswer) R.string.sound_finder_hint_choose else R.string.sound_finder_hint_listen),
        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.fillMaxWidth(), textAlign = androidx.compose.ui.text.style.TextAlign.Center)

    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Button(onClick = { haptics.performHapticFeedback(HapticFeedbackType.Confirm); finder.choose(SoundFinderRunner.Side.A) },
            enabled = finder.canAnswer, modifier = Modifier.weight(1f).heightIn(min = 56.dp)) {
            Text(stringResource(R.string.sound_finder_a_better))
        }
        Button(onClick = { haptics.performHapticFeedback(HapticFeedbackType.Confirm); finder.choose(SoundFinderRunner.Side.B) },
            enabled = finder.canAnswer, modifier = Modifier.weight(1f).heightIn(min = 56.dp)) {
            Text(stringResource(R.string.sound_finder_b_better))
        }
    }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        OutlinedButton(onClick = { finder.choose(null) }, enabled = finder.canAnswer, modifier = Modifier.weight(1f).heightIn(min = 52.dp)) {
            Text(stringResource(R.string.sound_finder_same), maxLines = 1)
        }
        // A quiet passage or one without this control: set the pair aside, it comes again later.
        if (finder.canSkip) OutlinedButton(onClick = finder::skip, modifier = Modifier.weight(1f).heightIn(min = 52.dp)) {
            Text(stringResource(R.string.sound_finder_skip), maxLines = 1)
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        if (finder.comparison > 1) {
            TextButton(onClick = finder::back) {
                Icon(Icons.AutoMirrored.Rounded.Undo, null)
                Text(stringResource(R.string.back), Modifier.padding(start = 6.dp))
            }
        }
        Spacer(Modifier.weight(1f))
        if (!playing) {
            // Tapping it leads to the music app (or a menu of them), the quickest way back to playing.
            MusicAppButton(labelWithoutApps = true) { _, onClick ->
                TextButton(onClick = onClick) {
                    Text(stringResource(R.string.sound_finder_music_hint), style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.error)
                }
            }
        }
    }
}

/** One side: a big card, filled and slightly larger while it plays. */
@Composable
private fun SideCard(side: SoundFinderRunner.Side, playing: Boolean, heard: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val scale by animateFloatAsState(if (playing) 1f else 0.95f, MaterialTheme.motionScheme.fastSpatialSpec(), label = "scale")
    val container by animateColorAsState(
        if (playing) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceContainerHigh, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "container")
    val content by animateColorAsState(
        if (playing) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface, MaterialTheme.motionScheme.defaultEffectsSpec(), label = "content")
    Card(
        onClick = onClick,
        shape = RoundedCornerShape(32.dp),
        colors = CardDefaults.cardColors(containerColor = container, contentColor = content),
        modifier = modifier.scale(scale).heightIn(min = 180.dp),
    ) {
        Column(Modifier.fillMaxWidth().padding(vertical = 28.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(if (side == SoundFinderRunner.Side.A) "A" else "B", fontSize = 64.sp, fontWeight = FontWeight.Bold)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(when { playing -> Icons.Rounded.GraphicEq; heard -> Icons.Rounded.Check; else -> Icons.Rounded.PlayArrow },
                    null, Modifier.size(18.dp))
                Text(stringResource(when { playing -> R.string.sound_finder_playing; heard -> R.string.sound_finder_heard
                    else -> R.string.sound_finder_listen }), Modifier.padding(start = 6.dp),
                    style = MaterialTheme.typography.labelLarge)
            }
        }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Result(model: AppModel, finder: SoundFinderRunner, onSave: () -> Unit, onDiscard: () -> Unit) {
    val names = soundNames.map { stringResource(it) }
    val buds by model.buds.collectAsStateWithLifecycle()
    Text(stringResource(if (finder.isFlat) R.string.sound_finder_flat_title else R.string.sound_finder_result_title),
        style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
    Text(stringResource(if (finder.isFlat) R.string.sound_finder_flat_text else R.string.sound_finder_result_text,
        model.presetName(finder.base, buds)), style = MaterialTheme.typography.bodyLarge)
    ToneBlob(finder.tone, names, onChange = finder::adjust, onFocus = {},
        modifier = Modifier.fillMaxWidth().widthIn(max = 420.dp).padding(vertical = 4.dp))
    Card(shape = RoundedCornerShape(20.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh)) {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
            names.forEachIndexed { i, n ->
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(n, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    val v = finder.tone[i].toInt()
                    Text(if (v > 0) "+$v dB" else "$v dB", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                }
            }
        }
    }
    if (!finder.isFlat) FoundChoices(finder.search.tone)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
        listOf(false to R.string.sound_finder_yours, true to R.string.sound_finder_factory).forEachIndexed { i, (factory, label) ->
            FilledTonalToggleButton(
                checked = finder.comparing == factory,
                onCheckedChange = { finder.compare(factory) },
                shapes = if (i == 0) ButtonGroupDefaults.connectedLeadingButtonShapes() else ButtonGroupDefaults.connectedTrailingButtonShapes(),
                contentPadding = PaddingValues(horizontal = 8.dp),
                modifier = Modifier.weight(1f),
            ) { Text(stringResource(label)) }
        }
    }
    when (finder.verdict) {
        BlindConfirmation.Verdict.CONFIRMED -> Note(Icons.Rounded.Verified, stringResource(R.string.sound_finder_verdict_confirmed))
        BlindConfirmation.Verdict.FACTORY_PREFERRED -> Note(Icons.Rounded.Warning, stringResource(R.string.sound_finder_verdict_factory))
        BlindConfirmation.Verdict.UNCLEAR -> Note(Icons.Rounded.Info, stringResource(R.string.sound_finder_verdict_unclear))
        null -> {}
    }
    if (finder.hadInconsistency) Note(Icons.Rounded.Warning, stringResource(R.string.sound_finder_inconsistent))
    else if (finder.search.checks.isNotEmpty()) Note(Icons.Rounded.Verified, stringResource(R.string.sound_finder_consistent))
    Note(Icons.Rounded.Info, stringResource(R.string.sound_finder_saved_note))
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        OutlinedButton(onClick = onDiscard) { Text(stringResource(R.string.hearing_discard)) }
        TextButton(onClick = finder::back) { Text(stringResource(R.string.back)) }
        Spacer(Modifier.weight(1f))
        Button(onClick = onSave) {
            Icon(Icons.Rounded.Check, null)
            Text(stringResource(R.string.sound_finder_save), Modifier.padding(start = 8.dp))
        }
    }
    Spacer(Modifier.height(8.dp))
}

/** What the comparisons found per control, in words: the sides were blind while choosing, so this is where the
 *  direction is revealed. From the search itself, not from dragging afterwards. */
@Composable
internal fun FoundChoices(found: List<Double>) {
    val words = listOf(
        Triple(R.string.choice_more_bass, R.string.choice_less_bass, R.string.choice_bass_same),
        Triple(R.string.choice_clearer_vocals, R.string.choice_relaxed_vocals, R.string.choice_vocals_same),
        Triple(R.string.choice_brighter_treble, R.string.choice_softer_treble, R.string.choice_treble_same),
    )
    Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(stringResource(R.string.choice_title), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
        found.forEachIndexed { i, v ->
            val (up, down, same) = words[i]
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(when { v > 0 -> Icons.Rounded.ArrowUpward; v < 0 -> Icons.Rounded.ArrowDownward; else -> Icons.Rounded.DragHandle },
                    null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(stringResource(when { v > 0 -> up; v < 0 -> down; else -> same }),
                    Modifier.padding(start = 10.dp).weight(1f), style = MaterialTheme.typography.bodyMedium)
                if (v != 0.0) Text(if (v > 0) "+${v.toInt()} dB" else "${v.toInt()} dB", style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun Bullet(text: String) {
    Row(verticalAlignment = Alignment.Top) {
        Text("•", Modifier.padding(end = 10.dp), color = MaterialTheme.colorScheme.primary)
        Text(text, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun Check(ok: Boolean, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(if (ok) Icons.Rounded.Check else Icons.Rounded.Error, null,
            tint = if (ok) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error)
        Text(text, Modifier.padding(start = 10.dp), style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun Note(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.Top) {
        Icon(icon, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text, Modifier.padding(start = 10.dp), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
