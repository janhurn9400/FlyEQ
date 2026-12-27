package io.github.janhurn9400.flyeq

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import io.github.janhurn9400.flyeq.race.BudsError
import io.github.janhurn9400.flyeq.race.BudsOption
import io.github.janhurn9400.flyeq.race.BudsSession
import io.github.janhurn9400.flyeq.race.DeviceSettings
import io.github.janhurn9400.flyeq.race.EQPreset
import io.github.janhurn9400.flyeq.race.FlyccMessage
import io.github.janhurn9400.flyeq.race.FunctionTestReport
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.race.OutgoingGuard
import io.github.janhurn9400.flyeq.race.PEQBand
import io.github.janhurn9400.flyeq.race.PEQSlots
import io.github.janhurn9400.flyeq.race.WriteAccess
import kotlinx.coroutines.delay

/**
 * Guided function test for earbuds that are not verified yet, mirror of the Apple app's `FunctionTest`. Each step is
 * started by the user. Writes only use the commands the app sends anyway (allowlisted, read back), and only on
 * experimental chips; read-only chips get the steps that just watch what the buds report. The state is saved first and
 * set back at the end. Step ids, results and the report are the same as on iOS and the Mac.
 */
class FunctionTest(private val model: AppModel) {
    sealed class Kind {
        data object Battery : Kind()
        data object TouchNoise : Kind()
        data object CaseLid : Kind()
        data class Noise(val mode: NoiseControl) : Kind()
        data class Preset(val preset: EQPreset) : Kind()
        data object CustomEQ : Kind()
        data object EqGroups : Kind()
        data object SlotSave : Kind()
        data object Options : Kind()

        val id: String
            get() = when (this) {
                Battery -> "battery"
                TouchNoise -> "touchNoise"
                CaseLid -> "caseLid"
                is Noise -> "noise.${mode.raw}"
                is Preset -> "preset.${preset.raw}"
                CustomEQ -> "customEQ"
                EqGroups -> "eqGroups"
                SlotSave -> "slotSave"
                Options -> "options"
            }
    }

    enum class Outcome(val raw: String) {
        PENDING("pending"), RUNNING("running"), OK("ok"), NOT_APPLIED("notApplied"), REJECTED("rejected"),
        NO_ANSWER("noAnswer"), BLOCKED("blocked"), OBSERVED("observed"), NOT_OBSERVED("notObserved"),
        SKIPPED("skipped"), INFO("info"),
    }

    enum class Answer(val raw: String) { YES("yes"), NO("no"), UNSURE("unsure") }

    data class Step(
        val kind: Kind,
        val outcome: Outcome = Outcome.PENDING,
        val answer: Answer? = null,
        val detail: String? = null,
    )

    private val session get() = model.session
    private val state get() = model.buds.value

    val writes: Boolean = state.writeAccess != WriteAccess.READ_ONLY
    val steps = mutableStateListOf<Step>()
    var index by mutableIntStateOf(0)
        private set
    var restored by mutableStateOf(true)
        private set
    var earbuds by mutableStateOf("")
    var comment by mutableStateOf("")

    private var backup: DeviceSettings? = null
    private var backupCustom: String? = null
    /** What played, also when it came from a slot on the earbuds. */
    private var backupChoice: AppModel.Choice? = null
    private var wrote = false
    /** The EQ group step switched with `0x0900`; the settings byte may not show it, so the preset is set again. */
    private var switchedGroup = false
    /** The save trial's backup while slot 1 holds the test curve; undone in [restore]. */
    private var oldTrial: BudsSession.OldLayoutTrial? = null

    init {
        val kinds = mutableListOf<Kind>(Kind.Battery, Kind.TouchNoise, Kind.CaseLid)
        if (writes) {
            val current = state.noiseControl
            kinds += model.noiseModes().filter { it != current }.map { Kind.Noise(it) }
            // A preset the buds have that is not playing (the Max V3 TB has only 3).
            val count = state.settings?.eqPresetCount ?: EQPreset.entries.size
            val playing = state.eqPreset
            val preset = when {
                playing == EQPreset.ULTRA_BASS -> EQPreset.SL_EQ
                count >= 5 -> EQPreset.ULTRA_BASS
                playing == EQPreset.SL_EQ -> EQPreset.entries[1]
                else -> EQPreset.SL_EQ
            }
            kinds += Kind.Preset(preset)
            if (state.allowsCustomEQ) kinds += Kind.CustomEQ
            // Chips without verified slots but with a live EQ (the Max V3 TB): how the EQ groups are numbered, the
            // first step towards saving EQs there.
            val oldLayout = state.allowsCustomEQ && state.writeAccess == WriteAccess.EXPERIMENTAL
            if (oldLayout) kinds += Kind.EqGroups
            kinds += Kind.Options
            // Last, the save trial (approved 2026-12-15): writes slot 1 on the headphones, undone at the end. After
            // "More Settings", because with the slot playing the settings EQ byte may point past the presets.
            if (oldLayout) kinds += Kind.SlotSave
        }
        steps.addAll(kinds.map { Step(it) })
    }

    val current: Step? get() = steps.getOrNull(index)
    val isFinished: Boolean get() = index >= steps.size
    val isRunning: Boolean get() = current?.outcome == Outcome.RUNNING

    /** English step title for the report (the screen shows the localized one). */
    fun reportTitle(kind: Kind): String = when (kind) {
        Kind.Battery -> "Battery level"
        Kind.TouchNoise -> "Switch the mode by hand"
        Kind.CaseLid -> "Open and close the case"
        is Kind.Noise -> "Noise Control: ${kind.mode.logName}"
        is Kind.Preset -> "EQ preset: ${model.presetName(kind.preset, state)}"
        Kind.CustomEQ -> "Custom EQ"
        Kind.EqGroups -> "EQ groups"
        Kind.SlotSave -> "Save to the headphones"
        Kind.Options -> "More Settings"
    }

    // Running

    suspend fun run() {
        val step = current ?: return
        if (step.outcome == Outcome.RUNNING) return
        if (backup == null && writes) {
            // Save the state before the first change (read, then write, then read back).
            backup = runCatching { session.readSettings() }.getOrNull()
            backupCustom = model.activeCustomID.value
            backupChoice = model.choice(state)
        }
        set(Outcome.RUNNING, null)
        when (val k = step.kind) {
            Kind.Battery -> {
                runCatching { session.readBattery() }
                val b = state.battery
                if (b != null) set(Outcome.INFO, "L ${b.left.percent} % · R ${b.right.percent} % · Case ${b.case.percent} %")
                else set(Outcome.NO_ANSWER, null)
            }
            Kind.TouchNoise -> watch { it is FlyccMessage.NoiseControlChanged }
            Kind.CaseLid -> {
                // Only a lid event or a battery push with the other lid state counts: these buds also push the battery
                // every 30 s and a status event after each settings read, which said nothing about the lid.
                val lidBefore = state.battery?.lidOpen
                watch {
                    (it is FlyccMessage.StatusEvent && it.event == BudsSession.CASE_EVENT) ||
                        (it is FlyccMessage.BatteryMsg && lidBefore != null && it.battery.lidOpen != lidBefore)
                }
            }
            is Kind.Noise -> write { session.setNoiseControl(k.mode) }
            is Kind.Preset -> write { session.setEQPreset(k.preset) }
            Kind.CustomEQ -> write { session.setCustomEQ(TRIAL_BANDS, masterGain = -6.0) }
            Kind.EqGroups -> testGroups()
            Kind.SlotSave -> testSlotSave()
            Kind.Options -> testOptions()
        }
    }

    fun answer(a: Answer) {
        if (index in steps.indices) steps[index] = steps[index].copy(answer = a)
    }

    fun next() {
        if (index in steps.indices && steps[index].outcome == Outcome.PENDING) {
            steps[index] = steps[index].copy(outcome = Outcome.SKIPPED)
        }
        index += 1
    }

    /** Sets back what the test changed. Called at the end and when the test is cancelled. */
    suspend fun restore() {
        if (!wrote) return
        wrote = false
        var ok = true
        // The save trial first: back to the old group, then the group list and slot 1 as they were.
        val trial = oldTrial
        val i = steps.indexOfFirst { it.kind == Kind.SlotSave }
        if (trial != null && i >= 0) {
            val detail = listOfNotNull(steps[i].detail).toMutableList()
            try {
                session.undoOldLayoutTrial(trial)
                detail += "Undone: group list and slot 1 as before, read back"
                oldTrial = null
            } catch (e: Exception) {
                ok = false
                detail += "Undo failed: ${model.message(e)}"
            }
            steps[i] = steps[i].copy(detail = detail.joinToString("\n"))
            switchedGroup = true
        }
        val b = backup
        b?.noiseControl?.let { n ->
            if (state.noiseControl != n) runCatching { session.setNoiseControl(n) }.onFailure { ok = false }
        }
        val custom = backupCustom
        if (custom != null) {
            model.applyCustom(custom)
        } else if (backupChoice != null && backupChoice !is AppModel.Choice.Preset) {
            if (model.choice(state) != backupChoice) model.restore(backupChoice) // it played from its slot
        } else {
            b?.eqPreset?.let { p ->
                if (switchedGroup || state.customEQ != null || state.eqPreset != p) runCatching { session.setEQPreset(p) }.onFailure { ok = false }
            }
        }
        switchedGroup = false
        restored = ok
    }

    val report: FunctionTestReport
        get() = FunctionTestReport(
            steps = steps.map {
                FunctionTestReport.Step(it.kind.id, reportTitle(it.kind), it.outcome.raw, it.answer?.raw, it.detail)
            },
            earbuds = earbuds.trim().ifEmpty { null },
            comment = comment.trim().ifEmpty { null },
            restored = restored,
        )

    // Helpers

    private fun set(outcome: Outcome, detail: String?) {
        if (index in steps.indices) steps[index] = steps[index].copy(outcome = outcome, detail = detail)
    }

    private suspend fun write(action: suspend () -> Unit) {
        wrote = true
        try {
            action()
            set(Outcome.OK, null)
        } catch (e: Exception) {
            set(outcome(e), model.message(e))
        }
    }

    /**
     * Waits for a message the buds send on their own. The detail lists every such message with its raw bytes and the
     * settings bytes that changed meanwhile (read before and after), so a report shows what the buds did even when
     * FlyEQ cannot decode it yet.
     */
    private suspend fun watch(match: (FlyccMessage) -> Boolean) {
        val before = runCatching { session.readSettings() }.getOrNull()
        val start = System.currentTimeMillis()
        val deadline = start + WATCH_SECONDS * 1000L
        var matched = false
        while (System.currentTimeMillis() < deadline) {
            if (session.unsolicited.any { it.time >= start && match(it.message) }) {
                matched = true
                delay(800) // follow-up messages (state pushes after the change)
                break
            }
            delay(200)
        }
        val lines = session.unsolicited.filter { it.time >= start }
            .map { "${describe(it.message)} | ${it.bytes.joinToString(" ") { b -> "%02X".format(b) }}" }
            .toMutableList()
        val after = before?.let { runCatching { session.readSettings() }.getOrNull() }
        if (before != null && after != null) {
            val changed = before.diff(after)
            lines += if (changed.isEmpty()) "Settings unchanged"
            else "Settings changed: " + changed.joinToString(", ") { "[%d] %02X→%02X".format(it.index, it.before, it.after) }
        }
        set(if (matched) Outcome.OBSERVED else Outcome.NOT_OBSERVED, lines.joinToString("\n").ifEmpty { null })
    }

    /**
     * Reads the `0x0901` group of every announced preset, then switches to another one with `0x0900`. Sends `0x0900`
     * only when the presets map to the groups 1…n one to one, so nothing but a factory curve is picked.
     */
    private suspend fun testGroups() {
        val count = state.settings?.eqPresetCount ?: 0
        if (count < 2) {
            set(Outcome.SKIPPED, "Settings announce $count presets")
            return
        }
        wrote = true
        val lines = mutableListOf<String>()
        try {
            lines += "At start: group ${session.readEQGroup() ?: "–"}"
            val presets = EQPreset.entries.take(count)
            val groups = mutableMapOf<EQPreset, Int?>()
            for (p in presets) {
                session.setEQPreset(p)
                val g = session.readEQGroup()
                lines += "${model.presetName(p, state)} → group ${g ?: "–"}"
                groups[p] = g
            }
            val start = backup?.eqPreset?.takeIf { it in presets } ?: presets[0]
            val target = presets.firstOrNull { it != start }
            val group = target?.let { groups[it] }
            if (groups.values.toSet() != (1..count).toSet() || group == null) {
                lines += "Groups don't match the presets one to one: 0x0900 not sent"
                set(Outcome.NOT_APPLIED, lines.joinToString("\n"))
                return
            }
            session.setEQPreset(start)
            delay(2000)
            switchedGroup = true
            session.selectFactoryGroup(group)
            val now = session.readEQGroup()
            val shown = state.eqPreset?.let { model.presetName(it, state) } ?: "–"
            lines += "0x0900 → group $group (${model.presetName(target, state)}): read back ${now ?: "–"}, settings show $shown"
            set(Outcome.OK, lines.joinToString("\n"))
        } catch (e: Exception) {
            lines += model.message(e)
            set(outcome(e), lines.joinToString("\n"))
        }
    }

    /**
     * Saves the trial bass boost to custom slot 1 on the old layout and switches to it; [restore] undoes it. Only after
     * the EQ groups step passed in this test.
     */
    private suspend fun testSlotSave() {
        if (steps.none { it.kind == Kind.EqGroups && it.outcome == Outcome.OK }) {
            set(Outcome.SKIPPED, "Needs the EQ groups step to pass first")
            return
        }
        wrote = true
        val lines = mutableListOf<String>()
        try {
            val trial = session.prepareOldLayoutTrial()
            oldTrial = trial
            val hex = trial.coef.joinToString(" ") { "%02X".format(it) }
            lines += "Backup: group list ${PEQSlots.parseGroupList(trial.groupList)?.size ?: 0} groups, slot 1 $hex, group ${trial.previousGroup ?: "–"}"
            switchedGroup = true
            session.oldLayoutTrialSave(trial, TRIAL_BANDS, -6.0)
            val now = session.readEQGroup()
            val byte = state.settings?.raw?.takeIf { it.size > 10 }?.let { "%02X".format(it[10]) } ?: "–"
            lines += "Saved to 0xF27C, group list → ${trial.group} groups, 0x0900 → group ${trial.group}: read back ${now ?: "–"}, settings EQ byte $byte"
            set(Outcome.OK, lines.joinToString("\n"))
        } catch (e: Exception) {
            lines += model.message(e)
            set(outcome(e), lines.joinToString("\n"))
        }
    }

    private suspend fun testOptions() {
        val lines = mutableListOf<String>()
        var failed = false
        for (option in BudsOption.entries) {
            if (!OutgoingGuard.isApproved(option) || !model.optionShown(option)) continue
            val old = state.settings?.value(option)
            val other = option.values.firstOrNull { it != old }
            if (old == null || old !in option.values || other == null) {
                lines += "${option.logName}: not readable"
                continue
            }
            wrote = true
            try {
                session.setOption(option, other)
                session.setOption(option, old)
                lines += "${option.logName}: OK"
            } catch (e: Exception) {
                failed = true
                lines += "${option.logName}: ${outcome(e).raw}"
                runCatching { session.setOption(option, old) }
            }
        }
        set(if (failed) Outcome.NOT_APPLIED else Outcome.OK, lines.joinToString("\n"))
    }

    companion object {
        /**
         * The bass boost (+9 dB around 80 Hz) padded with flat bands to the full 10, so the step sends a frame as long
         * as a real custom EQ: the 1-band frame passed on the Max V3 TB while 10-band EQs went unanswered.
         */
        val TRIAL_BANDS: List<PEQBand> = listOf(PEQBand(80.0, 9.0, 0.8)) +
            listOf(250, 500, 1000, 2000, 3000, 4000, 6000, 8000, 12000).map { PEQBand(it.toDouble(), 0.0, 1.4) }

        /** How long the watching steps wait for the buds to report something. */
        const val WATCH_SECONDS = 20

        fun outcome(e: Throwable): Outcome = when (e) {
            is BudsError.VerificationFailed -> Outcome.NOT_APPLIED
            is BudsError.Rejected -> Outcome.REJECTED
            is BudsError.Timeout, is BudsError.NotConnected -> Outcome.NO_ANSWER
            is BudsError.Blocked, is BudsError.UnverifiedChip -> Outcome.BLOCKED
            else -> Outcome.REJECTED
        }

        fun describe(m: FlyccMessage): String = when (m) {
            is FlyccMessage.BatteryMsg -> "Battery L ${m.battery.left.percent} R ${m.battery.right.percent} Case ${m.battery.case.percent}"
            is FlyccMessage.Settings -> "Settings"
            is FlyccMessage.SetAck -> "Set 0x%02X %s".format(m.setting, if (m.ok) "OK" else "rejected")
            is FlyccMessage.NoiseControlChanged -> "Noise Control → ${m.value.logName}"
            is FlyccMessage.GameModeChanged -> "Gaming mode ${if (m.on) "on" else "off"}"
            is FlyccMessage.StatusEvent -> "Status-Event 0x%02X".format(m.event)
            is FlyccMessage.Info -> "Device info"
            is FlyccMessage.NvkeyValue -> "NVKEY value"
            is FlyccMessage.PeqAck -> "Custom EQ ${if (m.ok) "OK" else "rejected"}"
            is FlyccMessage.Other -> "Packet 0x%04X: %s".format(m.packet.id, m.packet.payload.take(16).joinToString(" ") { "%02X".format(it) })
        }
    }
}
