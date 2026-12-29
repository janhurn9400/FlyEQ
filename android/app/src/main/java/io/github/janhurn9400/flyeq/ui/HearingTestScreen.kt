package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.material3.LoadingIndicator
import androidx.compose.foundation.layout.heightIn
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.ViewModel
import androidx.activity.compose.LocalActivity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Error
import androidx.compose.material.icons.rounded.Hearing
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.activity.compose.BackHandler
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.EQMode
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.GraphicEQ
import io.github.janhurn9400.flyeq.race.HearingProfile
import io.github.janhurn9400.flyeq.race.HearingSearch
import io.github.janhurn9400.flyeq.race.NoiseControl
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.HearingCompensation
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Runs the hearing test (mirror of the Apple `HearingTest`): right ear, then left, eight frequencies each, one
 * [HearingSearch] per frequency. During the test the buds play their factory tuning without the user's EQ or the
 * compensation, with noise cancellation on (approved commands, restored afterwards), and the media volume is held at
 * 50 %. The result is a [HearingCompensation] the app lays over every EQ. Also opens on an existing result to adjust it.
 */
class HearingTestRunner(private val model: AppModel, context: Context, private val scope: CoroutineScope, adjust: Boolean) {
    enum class Phase { INTRO, RUNNING, RESULT }
    /** Why the test waits. NOISE: the buds report a mode other than noise cancellation. */
    enum class Hold { NONE, USER, VOLUME, OUTPUT, EAR, NOISE }
    enum class Ear { RIGHT, LEFT }
    /** What the test sets up before the first tone (takes a few seconds; shown so it does not look stuck). */
    enum class Prep { AUDIO, TUNING, NOISE, VOLUME }

    private val audio = context.getSystemService(AudioManager::class.java)

    var phase by mutableStateOf(if (adjust && model.hearing.value != null) Phase.RESULT else Phase.INTRO); private set
    var hold by mutableStateOf(Hold.NONE); private set
    /** Set while getting ready, null once the tones start. */
    var preparing by mutableStateOf<Prep?>(null); private set
    var ear by mutableStateOf(Ear.RIGHT); private set
    var done by mutableIntStateOf(0); private set
    var falseTap by mutableStateOf(false); private set
    /** The result comes from a test just taken (Discard / Keep), not from opening an existing one (Remove / Done). */
    var isNew by mutableStateOf(false); private set

    private var tapped = false
    private var job: Job? = null
    private var stopJob: Job? = null
    /** The profile this test belongs to: its result never goes into another one. */
    private val profile = model.currentProfileID.value
    private var previousEQ: AppModel.Choice? = null
    private var previousNoise: NoiseControl? = null
    private var previousVolume: Int? = null
    /** The compensation before this screen opened: Discard goes back to it. */
    private val previousHearing = model.hearing.value
    private val base: EQPreset = model.hearingTestBase()
    private var finished = false

    /** Eight pitches per ear plus the 1 kHz retest. */
    val total = (HearingProfile.frequencies.size + 1) * Ear.entries.size
    private val targetVolume: Int get() = (audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC) * 0.5).roundToInt()
    private val volumeOK: Boolean get() = audio.getStreamVolume(AudioManager.STREAM_MUSIC) == targetVolume

    /** Media goes to Bluetooth headphones (the demo has none). */
    val bluetoothOutput: Boolean
        get() {
            if (model.isDemo) return true
            val types = setOf(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER)
            val devices = if (Build.VERSION.SDK_INT >= 33) {
                audio.getAudioDevicesForAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
            } else audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).toList()
            return devices.any { it.type in types }
        }

    fun start() {
        if (phase != Phase.INTRO || model.isBusyWithEarbuds()) return
        stopJob?.cancel() // the last test's stream is needed again
        val buds = model.buds.value
        previousEQ = model.choice(buds)
        previousNoise = buds.noiseControl
        done = 0
        // Factory tuning without own changes or compensation, and quiet surroundings: set up in prepare(), one step
        // after the other.
        model.hearingSuspended = true
        phase = Phase.RUNNING
        job = scope.launch { run() }
    }

    fun heard() { if (phase == Phase.RUNNING && hold == Hold.NONE) tapped = true }
    fun pause() { if (hold == Hold.NONE) hold = Hold.USER }

    fun resume() {
        if (hold == Hold.NOISE) { model.setNoise(NoiseControl.ANC); return } // continues once the buds report it
        if (hold == Hold.VOLUME) setVolume()
        if (hold == Hold.USER || hold == Hold.EAR || hold == Hold.VOLUME || (hold == Hold.OUTPUT && bluetoothOutput)) hold = Hold.NONE
    }

    var strength: Double
        get() = model.hearing.value?.strength ?: HearingProfile.DEFAULT_STRENGTH
        set(v) { if (ownsProfile) model.hearing.value?.let { model.setHearing(it.copy(strength = v)) } }

    var enabled: Boolean
        get() = model.hearing.value?.enabled ?: false
        set(v) { if (ownsProfile) model.hearing.value?.let { model.setHearing(it.copy(enabled = v)) } }

    /** Cancel or Discard: everything as before this screen opened. */
    fun cancel() {
        finished = true
        job?.cancel()
        if (phase == Phase.RUNNING) {
            restoreSurroundings()
            stopCarrierAfterRestore()
        } else stopCarrier()
        if (ownsProfile && model.hearing.value != previousHearing) model.setHearing(previousHearing)
    }

    private val ownsProfile get() = model.currentProfileID.value == profile

    /** Keep / Done / Remove. */
    fun close(remove: Boolean = false) {
        finished = true
        if (remove && ownsProfile) model.setHearing(null)
    }

    fun retake() {
        isNew = false
        phase = Phase.INTRO
    }

    /** Leaving the screen another way (back gesture) counts as cancel while the test runs, else keeps the result. */
    /** The page went away without Cancel or Done (back gesture): before the result nothing is kept, the result is. */
    fun leave() { if (!finished && phase != Phase.RESULT) cancel() }

    private fun restoreSurroundings() {
        model.hearingSuspended = false
        model.restore(previousEQ)
        // Outlives this screen (the back gesture disposes its scope). Compared only then: a test cancelled while getting
        // ready may still be switching noise cancellation on.
        previousNoise?.let(model::setNoiseLater)
        previousVolume?.let { audio.setStreamVolume(AudioManager.STREAM_MUSIC, it, 0) }
        previousVolume = null
    }

    private companion object {
        /** Closing the audio stream outlives the screen; its own scope may be gone by then. */
        val cleanup = CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.Main.immediate)
        /** The 1 kHz retest may differ this much (dB) before the result counts as uncertain. */
        const val RETEST_TOLERANCE = 10.0
        /** Taps at silence over the whole test from which the result counts as uncertain. */
        const val FALSE_TAP_LIMIT = 3
        /** Shortest time after a tone in which a tap still counts for it (ms). */
        const val RESPONSE_WINDOW_MS = 800L
        const val NOT_HEARD_LEVEL = HearingSearch.CEILING + HearingSearch.STEP
    }

    private fun setVolume() = audio.setStreamVolume(AudioManager.STREAM_MUSIC, targetVolume, 0)

    /**
     * One change at a time, with the audio stream already running. The earbuds' sound processor runs only while
     * audio streams to them (live EQ commands are refused otherwise), and switching the preset while the stream
     * starts hung the firmware (dropped connection on Mac and Android, 2026-12-06). So: open the stream (a silent
     * track that plays for the whole test) first, let it settle, then lay the factory tuning on live (no preset
     * switch), then noise control and volume.
     */
    private suspend fun prepare() = try {
        preparing = Prep.AUDIO
        startCarrier()
        delay(1500)
        preparing = Prep.TUNING
        model.playForHearingTest(base)
        waitForCommands()
        if (model.buds.value.noiseControl != NoiseControl.ANC) {
            preparing = Prep.NOISE
            delay(400)
            model.setNoise(NoiseControl.ANC)
            waitForCommands()
        }
        delay(400)
        preparing = Prep.VOLUME
        previousVolume = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
        setVolume()
        delay(1200) // let the volume change settle before the first tone
    } finally {
        preparing = null
    }

    /** Waits until no EQ or noise control command is on its way (at most 10 s). */
    private suspend fun waitForCommands() {
        repeat(100) {
            if (!model.isSendingCommands()) return
            delay(100)
        }
    }

    /** Silence on a loop: keeps the Bluetooth audio stream open between the tones (and the buds' DSP running). */
    private var carrier: AudioTrack? = null

    private fun startCarrier() {
        if (carrier != null) return
        val rate = 48000
        val frames = rate / 2
        carrier = runCatching {
            AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_FLOAT).setSampleRate(rate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
                .setBufferSizeInBytes(frames * 2 * 4)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
                .apply {
                    write(FloatArray(frames * 2), 0, frames * 2, AudioTrack.WRITE_BLOCKING)
                    setLoopPoints(0, frames, -1)
                    play()
                }
        }.getOrNull()
    }

    private fun stopCarrier() {
        carrier?.let { runCatching { it.stop() }; it.release() }
        carrier = null
    }

    /** Closes the audio stream only once the EQ is back, so the restore lands while the stream still runs. */
    private fun stopCarrierAfterRestore() {
        stopJob = cleanup.launch {
            delay(300)
            waitForCommands()
            delay(1000)
            stopCarrier()
        }
    }

    /** One pitch on one ear: a coarse and a fine run (a third when they disagree). */
    private suspend fun measure(index: Int, e: Ear, estimate: Double?): HearingSearch {
        val search = HearingSearch(catchTrial = Math.random() < 0.5,
            startLevel = HearingSearch.startLevel(estimate), orient = estimate == null)
        while (!search.done) {
            waitWhileHeld()
            currentCoroutineContext().ensureActive()
            tapped = false
            val level = search.currentLevel
            if (!playTone(HearingProfile.frequencies[index], level, e)) {
                // No sound came out (a call, the output changed): never count that as "not heard".
                if (hold == Hold.NONE) hold = Hold.USER
                continue
            }
            // Time to react, the Bluetooth delay included, and a pause of random length so the next tone is not
            // predictable. A tap anywhere in it belongs to this tone: near the threshold people often notice only
            // the last pulse, and a late tap must not count for the next, louder step.
            delay(RESPONSE_WINDOW_MS + (Math.random() * 400).toLong())
            if (hold != Hold.NONE) continue // paused meanwhile: play this step again
            if (tapped) {
                if (level == null) flashFalseTap()
                search.tap()
            } else search.timeout()
        }
        return search
    }

    private suspend fun run() {
        prepare()
        var inconsistent = false
        var falseTaps = 0
        val thresholds = mutableMapOf<Ear, List<Double>>()
        val notHeard = sortedSetOf<Double>()
        for (e in Ear.entries) {
            ear = e
            if (e == Ear.LEFT) { hold = Hold.EAR; waitWhileHeld() }
            val measured = MutableList<Double?>(HearingProfile.frequencies.size) { null }
            for (index in HearingProfile.order) {
                // Start a little below what is expected (the other ear at this pitch, else the nearest pitch
                // measured); without any estimate a coarse orientation run comes first.
                val estimate = thresholds[Ear.RIGHT]?.get(index) ?: HearingProfile.nearestMeasured(index, measured)
                val search = measure(index, e, estimate)
                measured[index] = search.threshold ?: NOT_HEARD_LEVEL
                falseTaps += search.falseTaps
                if (search.notHeard) notHeard += HearingProfile.frequencies[index]
                done++
            }
            val values = measured.map { it ?: NOT_HEARD_LEVEL }.toMutableList()
            // Reliability: 1 kHz once more, now with practice. The two results are averaged; far apart, the result
            // says so.
            val k = HearingProfile.order[0]
            val retest = measure(k, e, values[k])
            val again = retest.threshold ?: NOT_HEARD_LEVEL
            falseTaps += retest.falseTaps
            if (abs(again - values[k]) > RETEST_TOLERANCE) inconsistent = true
            values[k] = (values[k] + again) / 2
            done++
            thresholds[e] = values
        }
        if (falseTaps >= FALSE_TAP_LIMIT) inconsistent = true
        // The user's own EQ plays again, now with the new compensation on top (set while still suspended, so it is
        // sent once, by the restore).
        model.setHearing(HearingCompensation(thresholds[Ear.LEFT]!!, thresholds[Ear.RIGHT]!!, notHeard.toList(),
            previousHearing?.strength ?: HearingProfile.DEFAULT_STRENGTH, inconsistent = inconsistent))
        restoreSurroundings()
        stopCarrierAfterRestore()
        isNew = true
        phase = Phase.RESULT
    }

    private suspend fun waitWhileHeld() {
        while (true) {
            currentCoroutineContext().ensureActive()
            if (hold == Hold.NONE) {
                hold = when {
                    !bluetoothOutput -> Hold.OUTPUT
                    !volumeOK -> Hold.VOLUME
                    ancOff -> Hold.NOISE
                    else -> return
                }
            }
            delay(250)
            if (hold == Hold.OUTPUT && bluetoothOutput) hold = Hold.NONE
            if (hold == Hold.NOISE && !ancOff) hold = Hold.NONE
        }
    }

    /** The buds report a noise mode other than noise cancellation (unknown: the test does not wait). */
    private val ancOff: Boolean
        get() = model.buds.value.noiseControl.let { it != null && it != NoiseControl.ANC }

    private fun flashFalseTap() {
        falseTap = true
        scope.launch { delay(2500); falseTap = false }
    }

    /** Plays one step; false when nothing could be heard. [level] null = silence of the same length. */
    private suspend fun playTone(frequency: Double, level: Double?, ear: Ear): Boolean = withContext(Dispatchers.Default) {
        if (audio.mode != AudioManager.MODE_NORMAL) return@withContext false // ringing or in a call
        val rate = 48000
        val pulse = 0.225; val gap = 0.15; val ramp = 0.025
        val duration = 3 * pulse + 2 * gap
        val frames = (duration * rate).toInt()
        val data = FloatArray(frames * 2)
        if (level != null) {
            val amplitude = 10.0.pow(level / 20)
            val channel = if (ear == Ear.LEFT) 0 else 1
            for (i in 0 until frames) {
                val t = i.toDouble() / rate
                val inPulse = t % (pulse + gap)
                if (inPulse >= pulse) continue
                val edge = min(inPulse, pulse - inPulse)
                val env = if (edge < ramp) 0.5 - 0.5 * cos(PI * edge / ramp) else 1.0
                data[i * 2 + channel] = (amplitude * env * sin(2 * PI * frequency * t)).toFloat()
            }
        }
        val track = runCatching { AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_FLOAT).setSampleRate(rate)
                .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
            .setBufferSizeInBytes(data.size * 4)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build() }.getOrNull() ?: return@withContext false
        try {
            if (track.write(data, 0, data.size, AudioTrack.WRITE_BLOCKING) != data.size) return@withContext false
            track.play()
            delay((duration * 1000).toLong() + 80)
            // A stream the system took away stands still.
            val played = track.playbackHeadPosition >= frames / 2
            track.stop()
            played && audio.mode == AudioManager.MODE_NORMAL
        } catch (_: IllegalStateException) {
            false
        } finally {
            track.release()
        }
    }

    /** Debug, for screenshots: straight to the result, with thresholds that reproduce the maintainer's own test
     *  (+3 dB at 500 Hz, +2 dB at 1 kHz at 70 %, lows 11 dB weaker) instead of made-up numbers. */
    fun showSample() {
        val measured = listOf(-70.6, -67.1, -73.1, -79.9, -81.4, -80.2, -74.9, -71.0)
        model.setHearing(HearingCompensation(measured, measured, strength = 0.7))
        done = total
        isNew = true
        phase = Phase.RESULT
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
/** Keeps the hearing test across a configuration change (screen rotation); the activity is recreated, this is not. */
class HearingTestHolder : ViewModel() {
    var runner: HearingTestRunner? = null

    override fun onCleared() {
        runner?.leave()
    }
}

@Composable
fun HearingTestScreen(model: AppModel, adjust: Boolean, sheet: SheetClose = SheetClose(), onBack: () -> Unit,
                      onFindSound: () -> Unit = {}, sample: Boolean = false) {
    val context = LocalContext.current
    val activity = LocalActivity.current
    // The runner lives in a ViewModel: turning the phone recreates the activity, and the test (or its result
    // screen) must go on instead of starting over.
    val holder: HearingTestHolder = viewModel()
    val test = holder.runner ?: HearingTestRunner(model, context.applicationContext, holder.viewModelScope, adjust)
        .also { if (sample) it.showSample(); holder.runner = it }
    DisposableEffect(Unit) {
        onDispose {
            // Leaving the screen (not just turning the phone): cancel a running test, forget the runner.
            if (activity?.isChangingConfigurations != true) { test.leave(); holder.runner = null }
        }
    }

    // Back (gesture or arrow): at the start it just closes, the result is kept. While the test runs it pauses and
    // asks first; the gesture then shows no preview, the page stays.
    var confirmCancel by remember { mutableStateOf(false) }
    var pausedForConfirm by remember { mutableStateOf(false) }
    fun requestClose() {
        when (test.phase) {
            HearingTestRunner.Phase.INTRO -> { test.cancel(); onBack() }
            HearingTestRunner.Phase.RUNNING -> {
                if (confirmCancel) return  // already asking (a swipe reports several attempts)
                pausedForConfirm = test.hold == HearingTestRunner.Hold.NONE
                test.pause()
                confirmCancel = true
            }
            HearingTestRunner.Phase.RESULT -> { test.close(); onBack() }
        }
    }
    BackHandler(enabled = test.phase == HearingTestRunner.Phase.RUNNING) { requestClose() }
    // The sheet closes on a swipe at the start (nothing is lost) and on the result (it is kept); while the test runs
    // it springs back and asks.
    sheet.allowed = test.phase != HearingTestRunner.Phase.RUNNING
    sheet.onAttempt = ::requestClose
    if (confirmCancel) {
        val continueTest = { confirmCancel = false; if (pausedForConfirm) test.resume() }
        AlertDialog(
            onDismissRequest = continueTest,
            title = { Text(stringResource(R.string.hearing_cancel_title)) },
            text = { Text(stringResource(R.string.answers_lost)) },
            confirmButton = {
                TextButton(onClick = { confirmCancel = false; test.cancel(); onBack() },
                    colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                    Text(stringResource(R.string.hearing_cancel_test))
                }
            },
            dismissButton = { TextButton(onClick = continueTest) { Text(stringResource(R.string.hearing_continue_test)) } },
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
            title = { Text(stringResource(R.string.hearing_title)) },
            navigationIcon = {
                IconButton(onClick = ::requestClose) {
                    Icon(Icons.Rounded.Close, stringResource(R.string.close))
                }
            },
        )
        // Intro, test and result follow each other on the shared X axis (back to the intro to retake).
        val motion = MaterialTheme.motionScheme
        val distance = sharedAxisDistance()
        AnimatedContent(test.phase, label = "hearing", transitionSpec = {
            sharedAxisX(motion, distance, forward = targetState.ordinal > initialState.ordinal)
        }) { phase ->
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp)
                    .padding(bottom = 24.dp).navigationBarsPadding(),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                when (phase) {
                    HearingTestRunner.Phase.INTRO -> Intro(model, test)
                    HearingTestRunner.Phase.RUNNING -> Running(test)
                    HearingTestRunner.Phase.RESULT -> Result(model, test, onDone = onBack, onFindSound = onFindSound)
                }
            }
        }
    } }
}

@Composable
private fun Intro(model: AppModel, test: HearingTestRunner) {
    var bluetooth by remember { mutableStateOf(test.bluetoothOutput) }
    val buds by model.buds.collectAsStateWithLifecycle()
    var busy by remember { mutableStateOf(model.isBusyWithEarbuds()) }
    LaunchedEffect(Unit) { while (true) { bluetooth = test.bluetoothOutput; busy = model.isBusyWithEarbuds(); delay(400) } }
    val canWrite = model.canUseHearing(buds)

    Icon(Icons.Rounded.Hearing, null, Modifier.size(44.dp), tint = MaterialTheme.colorScheme.primary)
    Text(stringResource(R.string.hearing_intro_title), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
    Text(stringResource(R.string.hearing_intro_text), style = MaterialTheme.typography.bodyLarge)
    Bullet(stringResource(R.string.hearing_bullet_quiet))
    Bullet(stringResource(R.string.hearing_bullet_filter))
    Bullet(stringResource(R.string.hearing_bullet_fit))
    Bullet(stringResource(R.string.hearing_bullet_tap))
    Bullet(stringResource(R.string.hearing_bullet_time))
    Bullet(stringResource(R.string.hearing_bullet_medical))
    if (!AppModel.canWrite(buds)) Check(false, stringResource(R.string.hearing_check_connect))
    else if (!canWrite) Check(false, stringResource(R.string.hearing_check_chip))
    else if (busy) Check(false, stringResource(R.string.earbuds_busy))
    Check(bluetooth, stringResource(if (bluetooth) R.string.hearing_check_output_ok else R.string.hearing_check_output))
    Check(true, stringResource(R.string.hearing_check_volume))
    // The page's main action: full width and taller, like the start of a test on iOS.
    Button(onClick = test::start, enabled = canWrite && bluetooth && !busy, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)) {
        Icon(Icons.Rounded.PlayArrow, null)
        Text(stringResource(R.string.hearing_start), Modifier.padding(start = 8.dp))
    }
}

/** Settings › Sound: hearing test and Personal Tuning, Find My Sound, and the history of "Describe your sound". */
@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun HearingSection(model: AppModel, buds: io.github.janhurn9400.flyeq.race.BudsState, onHearing: (adjust: Boolean) -> Unit,
                   onFindSound: () -> Unit, onDescriptions: () -> Unit) {
    val hearing by model.hearing.collectAsStateWithLifecycle()
    val custom by model.customEQs.collectAsStateWithLifecycle()
    val pendingSlot by model.pendingSlot.collectAsStateWithLifecycle()
    // Personal Tuning switched or changed: the slots keep the old one until written again.
    val old = remember(custom, buds, hearing, pendingSlot) { model.slotsWithOldTuning(buds) }
    val usable = model.canUseHearing(buds)
    @Composable
    fun row(title: Int, icon: androidx.compose.ui.graphics.vector.ImageVector, enabled: Boolean = true, onClick: () -> Unit) = ListItem(
        onClick = onClick, enabled = enabled,
        leadingContent = { Icon(icon, null) },
        trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
        colors = transparentItem(),
    ) { Text(stringResource(title)) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section(stringResource(R.string.section_hearing)) {
            Column {
                val h = hearing
                if (h == null) row(R.string.hearing_test_row, Icons.Rounded.Hearing, usable) { onHearing(false) }
                else {
                    ListItem(
                        headlineContent = { Text(stringResource(R.string.hearing_compensation)) },
                        leadingContent = { Icon(Icons.Rounded.Hearing, null) },
                        trailingContent = {
                            Switch(checked = h.enabled, enabled = usable, onCheckedChange = { model.setHearing(h.copy(enabled = it)) })
                        },
                        colors = transparentItem(),
                    )
                    Column(Modifier.padding(horizontal = 16.dp)) {
                        Row {
                            Text(stringResource(R.string.hearing_strength), style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                            Text("${(h.strength * 100).roundToInt()} %", color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        ValueSlider(value = h.strength.toFloat(), onValueChange = {
                            model.setHearing(h.copy(strength = (it * 10).roundToInt() / 10.0))
                        }, valueRange = 0f..1f, steps = 9, enabled = h.enabled && usable)
                    }
                    AnimatedVisibility(old.isNotEmpty(), enter = expandIn(), exit = collapseOut()) {
                        Column(Modifier.padding(16.dp, 4.dp, 16.dp, 0.dp)) {
                            // Kept while it folds away, so it does not count down to 0 on the way.
                            var count by remember { mutableIntStateOf(old.size) }
                            if (old.isNotEmpty()) count = old.size
                            Text(androidx.compose.ui.res.pluralStringResource(R.plurals.slots_old_tuning, count, count),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            TextButton(onClick = model::updateSlotsForTuning, enabled = pendingSlot == null,
                                contentPadding = androidx.compose.foundation.layout.PaddingValues(0.dp)) { Text(stringResource(R.string.slots_update_tuning)) }
                        }
                    }
                    row(R.string.hearing_adjust, Icons.Rounded.Tune) { onHearing(true) }
                }
                row(R.string.sound_finder_row, Icons.Rounded.LibraryMusic, usable, onFindSound)
                // Only the history and intro of "Describe your sound"; describing itself starts in an EQ's editor.
                row(R.string.ds_history, Icons.Rounded.History, onClick = onDescriptions)
            }
        }
        if (!usable) Footer(stringResource(if (buds.isReady) R.string.hearing_cant else R.string.hearing_connect))
        Footer(stringResource(if (hearing == null) R.string.hearing_test_detail else R.string.hearing_compensation_detail))
        Footer(stringResource(R.string.sound_finder_footer))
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

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Running(test: HearingTestRunner) {
    val haptics = LocalHapticFeedback.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(stringResource(if (test.ear == HearingTestRunner.Ear.RIGHT) R.string.hearing_ear_right else R.string.hearing_ear_left),
            style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        Text(stringResource(R.string.hearing_progress, test.done, test.total), style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    LinearWavyProgressIndicator(progress = { test.done.toFloat() / test.total }, modifier = Modifier.fillMaxWidth())
    val step = test.preparing
    if (step != null) {
        // The first seconds: what is being set up, so it does not look stuck.
        Column(Modifier.fillMaxWidth().heightIn(min = 240.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)) {
            LoadingIndicator()
            Text(stringResource(R.string.hearing_preparing), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            val motion = MaterialTheme.motionScheme
            AnimatedContent(step, label = "prep", transitionSpec = { fadeThrough(motion) }) { s ->
                Text(stringResource(when (s) {
                    HearingTestRunner.Prep.AUDIO -> R.string.hearing_prep_audio
                    HearingTestRunner.Prep.TUNING -> R.string.hearing_prep_tuning
                    HearingTestRunner.Prep.NOISE -> R.string.hearing_prep_noise
                    HearingTestRunner.Prep.VOLUME -> R.string.hearing_prep_volume
                }), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Text(stringResource(R.string.hearing_prep_detail), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        }
    } else if (test.hold == HearingTestRunner.Hold.NONE) {
        Box(Modifier.fillMaxWidth().padding(vertical = 12.dp), contentAlignment = Alignment.Center) {
            Button(
                onClick = { haptics.performHapticFeedback(HapticFeedbackType.ContextClick); test.heard() },
                shape = CircleShape,
                modifier = Modifier.size(220.dp),
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(Icons.Rounded.Hearing, null, Modifier.size(48.dp))
                    Text(stringResource(R.string.hearing_i_hear_it), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                }
            }
        }
        Text(stringResource(if (test.falseTap) R.string.hearing_false_tap else R.string.hearing_tap_hint),
            style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
            color = if (test.falseTap) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            FilledTonalButton(onClick = test::pause) {
                Icon(Icons.Rounded.Pause, null)
                Text(stringResource(R.string.hearing_pause), Modifier.padding(start = 8.dp))
            }
        }
    } else {
        val (title, detail, action) = when (test.hold) {
            HearingTestRunner.Hold.EAR -> Triple(R.string.hearing_hold_ear, R.string.hearing_hold_ear_detail, R.string.hearing_continue)
            HearingTestRunner.Hold.VOLUME -> Triple(R.string.hearing_hold_volume, R.string.hearing_hold_volume_detail, R.string.hearing_hold_volume_action)
            HearingTestRunner.Hold.NOISE -> Triple(R.string.hearing_hold_noise, R.string.hearing_hold_noise_detail, R.string.hearing_hold_noise_action)
            HearingTestRunner.Hold.OUTPUT -> Triple(R.string.hearing_hold_output, R.string.hearing_hold_output_detail, R.string.hearing_continue)
            else -> Triple(R.string.hearing_hold_paused, R.string.hearing_hold_paused_detail, R.string.hearing_continue)
        }
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh)) {
            Column(Modifier.fillMaxWidth().padding(20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(stringResource(title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                Text(stringResource(detail), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Button(onClick = test::resume) { Text(stringResource(action)) }
            }
        }
    }
}

@Composable
private fun Result(model: AppModel, test: HearingTestRunner, onDone: () -> Unit, onFindSound: () -> Unit) {
    val hearing by model.hearing.collectAsStateWithLifecycle()
    val h = hearing ?: return
    val gains = h.gains
    Text(stringResource(R.string.hearing_result_title), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
    Text(stringResource(if (gains.all { it == 0.0 }) R.string.hearing_result_flat else R.string.hearing_result_text),
        style = MaterialTheme.typography.bodyLarge)
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh)) {
        GainBars(gains, Modifier.fillMaxWidth().height(170.dp).padding(14.dp).alpha(if (h.enabled) 1f else 0.4f))
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(stringResource(R.string.hearing_compare), style = MaterialTheme.typography.titleSmall, modifier = Modifier.weight(1f))
        Switch(checked = h.enabled, onCheckedChange = { test.enabled = it })
    }
    Column {
        Row {
            Text(stringResource(R.string.hearing_strength), style = MaterialTheme.typography.titleSmall, modifier = Modifier.weight(1f))
            Text("${(h.strength * 100).roundToInt()} %", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        ValueSlider(value = h.strength.toFloat(), onValueChange = { test.strength = (it * 10).roundToInt() / 10.0 },
            valueRange = 0f..1f, steps = 9, enabled = h.enabled)
        Text(stringResource(R.string.hearing_strength_detail), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    h.balanceHint?.let { b ->
        Note(Icons.Rounded.Info, stringResource(if (b > 0) R.string.hearing_balance_left else R.string.hearing_balance_right,
            abs(b).roundToInt()))
    }
    if (h.notHeard.isNotEmpty()) {
        Note(Icons.Rounded.Warning, stringResource(R.string.hearing_not_heard, h.notHeard.joinToString(", ", transform = ::hz)))
    }
    h.lowLoss?.let { low -> Note(Icons.Rounded.Info, stringResource(R.string.hearing_low_loss, low.roundToInt())) }
    if (h.inconsistent) Note(Icons.Rounded.Warning, stringResource(R.string.hearing_inconsistent))
    Note(Icons.Rounded.Info, stringResource(R.string.hearing_saved_note))
    if (test.isNew) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedButton(onClick = { test.cancel(); onDone() }) { Text(stringResource(R.string.hearing_discard)) }
            Button(onClick = { test.close(); onDone() }) {
                Icon(Icons.Rounded.Check, null)
                Text(stringResource(R.string.hearing_keep), Modifier.padding(start = 8.dp))
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            OutlinedButton(onClick = { test.close(); onFindSound() }) {
                Text(stringResource(R.string.hearing_keep_find_sound))
            }
            val hadFound = remember { model.customEQs.value.any { it.found != null } }
            Text(stringResource(if (hadFound) R.string.hearing_find_sound_again else R.string.hearing_find_sound_detail), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { test.close(remove = true); onDone() },
                colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                Text(stringResource(R.string.hearing_remove))
            }
            OutlinedButton(onClick = test::retake) { Text(stringResource(R.string.hearing_retake)) }
            Spacer(Modifier.weight(1f))
            Button(onClick = { test.close(); onDone() }) { Text(stringResource(R.string.hearing_done)) }
        }
    }
}

private fun hz(f: Double): String =
    if (f >= 1000) (f / 1000).let { k -> if (k % 1 == 0.0) "${k.toInt()} kHz" else "$k kHz" } else "${f.toInt()} Hz"

@Composable
private fun Note(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.Top) {
        Icon(icon, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text, Modifier.padding(start = 10.dp), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun GainBars(gains: List<Double>, modifier: Modifier) {
    // The bars grow one after another from low to high pitches when the result appears.
    val spring = MaterialTheme.motionScheme.slowSpatialSpec<Float>()
    val grow = remember { GraphicEQ.labels.map { Animatable(0f) } }
    LaunchedEffect(Unit) {
        grow.forEachIndexed { i, a -> launch { delay(i * 45L); a.animateTo(1f, spring) } }
    }
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Bottom) {
        GraphicEQ.labels.forEachIndexed { i, label ->
            val g = (gains.getOrNull(i) ?: 0.0) * grow[i].value
            Column(Modifier.weight(1f).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                val shown = gains.getOrNull(i) ?: 0.0
                Text(if (shown > 0) "+${shown.toInt()}" else "0", style = MaterialTheme.typography.labelSmall,
                    color = if (g > 0) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant)
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.BottomCenter) {
                    Box(Modifier.fillMaxWidth().fillMaxHeight((g / HearingProfile.MAX_BOOST).toFloat().coerceAtLeast(0.03f))
                        .background(MaterialTheme.colorScheme.primary.copy(alpha = if (g > 0) 1f else 0.3f), RoundedCornerShape(4.dp)))
                }
                Spacer(Modifier.height(4.dp))
                Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}
