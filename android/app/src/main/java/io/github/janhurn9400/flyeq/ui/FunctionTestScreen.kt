package io.github.janhurn9400.flyeq.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.Block
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.HelpOutline
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material.icons.rounded.TouchApp
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.FunctionTest
import io.github.janhurn9400.flyeq.FunctionTest.Answer
import io.github.janhurn9400.flyeq.FunctionTest.Kind
import io.github.janhurn9400.flyeq.FunctionTest.Outcome
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.ui.share.shareFile
import kotlinx.coroutines.launch

/** Settings › About row that opens the guided function test (earbuds that are not verified yet). */
@Composable
fun FunctionTestRow(model: AppModel) {
    var open by rememberSaveable { mutableStateOf(false) }
    androidx.compose.material3.ListItem(
        onClick = { open = true },
        leadingContent = { Icon(Icons.Rounded.TouchApp, null) },
        supportingContent = { Text(stringResource(R.string.ft_row_detail)) },
        colors = transparentItem(),
    ) { Text(stringResource(R.string.ft_title)) }
    if (open) FunctionTestDialog(model) { open = false }
}

/** The guided function test as a full-screen dialog, same steps and report as on iOS and the Mac. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FunctionTestDialog(model: AppModel, onClose: () -> Unit) {
    val test = remember { FunctionTest(model) }
    val scope = rememberCoroutineScope()
    var started by rememberSaveable { mutableStateOf(false) }
    val close: () -> Unit = {
        scope.launch {
            test.restore()
            onClose()
        }
    }
    Dialog(onDismissRequest = close, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        BackHandler(onBack = close)
        Scaffold(
            topBar = {
                TopAppBar(
                    title = { Text(stringResource(R.string.ft_title)) },
                    actions = {
                        TextButton(onClick = close, enabled = !test.isRunning) {
                            Text(stringResource(if (test.isFinished) R.string.ft_done else R.string.ft_cancel))
                        }
                    },
                )
            },
        ) { padding ->
            Column(
                Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState()).padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                AnimatedContent(targetState = when {
                    !started -> -1
                    test.isFinished -> Int.MAX_VALUE
                    else -> test.index
                }, label = "step") { page ->
                    when (page) {
                        -1 -> Intro(test) { started = true }
                        Int.MAX_VALUE -> Finish(model, test)
                        else -> StepPage(model, test)
                    }
                }
            }
        }
    }
}

@Composable
private fun Intro(test: FunctionTest, onStart: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(stringResource(R.string.ft_intro_title), style = MaterialTheme.typography.headlineSmall)
        Bullet(Icons.Rounded.TouchApp, stringResource(R.string.ft_intro_steps))
        if (test.writes) Bullet(Icons.AutoMirrored.Rounded.Undo, stringResource(R.string.ft_intro_writes))
        else Bullet(Icons.Rounded.Visibility, stringResource(R.string.ft_intro_read_only))
        Bullet(Icons.Rounded.Lock, stringResource(R.string.ft_intro_nothing_sent))
        Bullet(Icons.Rounded.Schedule, stringResource(R.string.ft_intro_duration, maxOf(1, test.steps.size / 3), test.steps.size))
        Spacer(Modifier.height(4.dp))
        Button(onClick = onStart, modifier = Modifier.fillMaxWidth()) {
            Icon(Icons.Rounded.PlayArrow, null)
            Text(stringResource(R.string.ft_start), Modifier.padding(start = 8.dp))
        }
    }
}

@Composable
private fun Bullet(icon: ImageVector, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(icon, null, Modifier.size(22.dp), tint = MaterialTheme.colorScheme.primary)
        Text(text, style = MaterialTheme.typography.bodyLarge)
    }
}

@Composable
private fun StepPage(model: AppModel, test: FunctionTest) {
    val buds by model.buds.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val step = test.current ?: return
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(stringResource(R.string.ft_step_of, test.index + 1, test.steps.size),
            style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
        Text(title(model, buds, step.kind), style = MaterialTheme.typography.headlineSmall)
        Text(instruction(step.kind), style = MaterialTheme.typography.bodyLarge)
        Button(
            onClick = { scope.launch { test.run() } },
            enabled = !test.isRunning,
            modifier = Modifier.fillMaxWidth(),
        ) {
            if (test.isRunning) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
            else Text(stringResource(if (step.outcome == Outcome.PENDING) actionTitle(step.kind) else R.string.ft_again))
        }
        OutcomeCard(step)
        val q = question(step.kind)
        if (q != null && step.outcome != Outcome.PENDING && step.outcome != Outcome.RUNNING) {
            Text(stringResource(q.first, *q.second.map { stringResource(it) }.toTypedArray()),
                style = MaterialTheme.typography.titleMedium)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AnswerButton(test, step, Answer.YES, R.string.ft_yes)
                AnswerButton(test, step, Answer.NO, R.string.ft_no)
                AnswerButton(test, step, Answer.UNSURE, R.string.ft_unsure)
            }
        }
        val done = step.outcome != Outcome.PENDING && step.outcome != Outcome.RUNNING
        OutlinedButton(onClick = { test.next() }, enabled = !test.isRunning, modifier = Modifier.fillMaxWidth()) {
            Text(stringResource(if (done) R.string.ft_continue else R.string.ft_skip))
        }
    }
}

@Composable
private fun AnswerButton(test: FunctionTest, step: FunctionTest.Step, a: Answer, label: Int) {
    if (step.answer == a) {
        Button(onClick = { test.answer(a) }) { Text(stringResource(label)) }
    } else {
        FilledTonalButton(onClick = { test.answer(a) }) { Text(stringResource(label)) }
    }
}

@Composable
private fun OutcomeCard(step: FunctionTest.Step) {
    val (icon, tint, label) = when (step.outcome) {
        Outcome.PENDING, Outcome.RUNNING -> return
        Outcome.OK -> Triple(Icons.Rounded.CheckCircle, Color(0xFF34A853), R.string.ft_outcome_ok)
        Outcome.INFO -> Triple(Icons.Rounded.Info, MaterialTheme.colorScheme.primary, R.string.ft_outcome_info)
        Outcome.OBSERVED -> Triple(Icons.Rounded.Sensors, Color(0xFF34A853), R.string.ft_outcome_observed)
        Outcome.NOT_OBSERVED -> Triple(Icons.Rounded.HelpOutline, Color(0xFFF29900), R.string.ft_outcome_not_observed)
        Outcome.NOT_APPLIED -> Triple(Icons.Rounded.Cancel, MaterialTheme.colorScheme.error, R.string.ft_outcome_not_applied)
        Outcome.REJECTED -> Triple(Icons.Rounded.Block, MaterialTheme.colorScheme.error, R.string.ft_outcome_rejected)
        Outcome.NO_ANSWER -> Triple(Icons.Rounded.Schedule, Color(0xFFF29900), R.string.ft_outcome_no_answer)
        Outcome.BLOCKED -> Triple(Icons.Rounded.Lock, MaterialTheme.colorScheme.onSurfaceVariant, R.string.ft_outcome_blocked)
        Outcome.SKIPPED -> Triple(Icons.Rounded.FastForward, MaterialTheme.colorScheme.onSurfaceVariant, R.string.ft_outcome_skipped)
    }
    Card(colors = CardDefaults.cardColors(containerColor = paneColor()), modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(icon, null, tint = tint)
                Text(stringResource(label), style = MaterialTheme.typography.titleSmall)
            }
            step.detail?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun Finish(model: AppModel, test: FunctionTest) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var saving by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(stringResource(R.string.ft_thanks), style = MaterialTheme.typography.headlineSmall)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(if (test.restored) Icons.Rounded.CheckCircle else Icons.Rounded.Warning, null,
                tint = if (test.restored) Color(0xFF34A853) else Color(0xFFF29900))
            Text(stringResource(if (test.restored) R.string.ft_restored else R.string.ft_not_restored))
        }
        Text(stringResource(R.string.ft_optional), style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        OutlinedTextField(test.earbuds, { test.earbuds = it }, Modifier.fillMaxWidth(),
            label = { Text(stringResource(R.string.ft_earbuds_hint)) }, singleLine = true)
        OutlinedTextField(test.comment, { test.comment = it }, Modifier.fillMaxWidth(),
            label = { Text(stringResource(R.string.ft_notes_hint)) }, minLines = 2)
        Text(stringResource(R.string.ft_report_note), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        Button(
            onClick = {
                saving = true
                scope.launch {
                    try {
                        test.restore()
                        model.makeDiagnostics(test.report)?.let { shareFile(context, it.jsonData(), it.fileName, "application/json") }
                    } finally {
                        saving = false
                    }
                }
            },
            enabled = !saving,
            modifier = Modifier.fillMaxWidth(),
        ) {
            Icon(Icons.Rounded.Download, null)
            Text(stringResource(if (saving) R.string.ft_reading else R.string.ft_save_report), Modifier.padding(start = 8.dp))
        }
    }
}

// Texts

@Composable
private fun title(model: AppModel, buds: io.github.janhurn9400.flyeq.race.BudsState, kind: Kind): String = when (kind) {
    Kind.Battery -> stringResource(R.string.ft_battery)
    Kind.TouchNoise -> stringResource(R.string.ft_touch_noise)
    Kind.CaseLid -> stringResource(R.string.ft_case_lid)
    is Kind.Noise -> stringResource(R.string.ft_noise, stringResource(kind.mode.title()))
    is Kind.Preset -> stringResource(R.string.ft_preset, model.presetName(kind.preset, buds))
    Kind.CustomEQ -> stringResource(R.string.ft_custom_eq)
    Kind.EqGroups -> stringResource(R.string.ft_eq_groups)
    Kind.SlotSave -> stringResource(R.string.ft_slot_save)
    Kind.Options -> stringResource(R.string.ft_options)
}

@Composable
private fun instruction(kind: Kind): String = when (kind) {
    Kind.Battery -> stringResource(R.string.ft_battery_hint)
    Kind.TouchNoise -> stringResource(R.string.ft_touch_noise_hint, FunctionTest.WATCH_SECONDS)
    Kind.CaseLid -> stringResource(R.string.ft_case_lid_hint, FunctionTest.WATCH_SECONDS)
    is Kind.Noise -> stringResource(R.string.ft_noise_hint)
    is Kind.Preset -> stringResource(R.string.ft_preset_hint)
    Kind.CustomEQ -> stringResource(R.string.ft_custom_eq_hint)
    Kind.EqGroups -> stringResource(R.string.ft_eq_groups_hint)
    Kind.SlotSave -> stringResource(R.string.ft_slot_save_hint)
    Kind.Options -> stringResource(R.string.ft_options_hint)
}

private fun actionTitle(kind: Kind): Int = when (kind) {
    Kind.Battery -> R.string.ft_read
    Kind.TouchNoise, Kind.CaseLid -> R.string.ft_watch
    Kind.Options -> R.string.ft_check
    else -> R.string.ft_send
}

/** The question the user answers by tap (string and format arguments), null where the result is automatic. */
private fun question(kind: Kind): Pair<Int, List<Int>>? = when (kind) {
    Kind.Battery -> R.string.ft_q_battery to emptyList()
    Kind.TouchNoise, Kind.CaseLid, Kind.Options -> null
    is Kind.Noise -> R.string.ft_q_noise to listOf(kind.mode.title())
    is Kind.Preset -> R.string.ft_q_preset to emptyList()
    Kind.CustomEQ -> R.string.ft_q_custom_eq to emptyList()
    Kind.EqGroups -> R.string.ft_q_eq_groups to emptyList()
    Kind.SlotSave -> R.string.ft_q_custom_eq to emptyList()
}
