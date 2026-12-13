package io.github.janhurn9400.flyeq.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.ExtraSetting

/** Localized title of a read-only setting. */
@Composable
fun extraTitle(s: ExtraSetting): String = stringResource(when (s) {
    ExtraSetting.DOUBLE_TAP_LEFT -> R.string.extra_double_tap_left
    ExtraSetting.DOUBLE_TAP_RIGHT -> R.string.extra_double_tap_right
    ExtraSetting.PRESS_AND_HOLD_LEFT -> R.string.extra_press_hold_left
    ExtraSetting.PRESS_AND_HOLD_RIGHT -> R.string.extra_press_hold_right
    ExtraSetting.TRIPLE_TAP_LEFT -> R.string.extra_triple_tap_left
    ExtraSetting.TRIPLE_TAP_RIGHT -> R.string.extra_triple_tap_right
    ExtraSetting.FIVE_TAPS_LEFT -> R.string.extra_five_taps_left
    ExtraSetting.FIVE_TAPS_RIGHT -> R.string.extra_five_taps_right
    ExtraSetting.TOUCH_WHILE_WORN -> R.string.extra_touch_while_worn
    ExtraSetting.IN_EAR_SENSITIVITY_LEFT -> R.string.extra_in_ear_left
    ExtraSetting.IN_EAR_SENSITIVITY_RIGHT -> R.string.extra_in_ear_right
    ExtraSetting.HEY_SIRI -> R.string.extra_hey_siri
    ExtraSetting.CONNECTION_POPUP -> R.string.extra_popup
    ExtraSetting.CASE_CHIME -> R.string.extra_case_chime
    ExtraSetting.HEAD_GESTURES -> R.string.extra_head_gestures
    ExtraSetting.MULTIPOINT -> R.string.extra_multipoint
    ExtraSetting.MULTIPOINT_SWITCHING -> R.string.extra_multipoint_switching
    ExtraSetting.ADAPTIVE_ANC -> R.string.extra_adaptive_anc
    ExtraSetting.VIVID_TRANSPARENCY -> R.string.extra_vivid_transparency
    ExtraSetting.DIGITAL_CROWN -> R.string.extra_digital_crown
    ExtraSetting.ANC_BUTTON -> R.string.extra_anc_button
})

private val VALUE_NAMES = mapOf(
    "Voice Control" to R.string.extra_v_voice, "ANC / Transparency" to R.string.extra_v_anc_trans,
    "ANC / Off / Transparency" to R.string.extra_v_anc_off_trans, "Off / Transparency / Adaptive" to R.string.extra_v_off_trans_adapt,
    "Off / Adaptive / ANC" to R.string.extra_v_off_adapt_anc, "Transparency / Adaptive / ANC" to R.string.extra_v_trans_adapt_anc,
    "Off / Transparency" to R.string.extra_v_off_trans, "Off / Adaptive" to R.string.extra_v_off_adapt,
    "Off / ANC" to R.string.extra_v_off_anc, "Transparency / Adaptive" to R.string.extra_v_trans_adapt,
    "Adaptive / ANC" to R.string.extra_v_adapt_anc, "Off / Transparency / Adaptive / ANC" to R.string.extra_v_all4,
    "Play / Pause" to R.string.extra_v_play_pause, "Next Track" to R.string.extra_v_next, "Previous Track" to R.string.extra_v_previous,
    "Off" to R.string.extra_v_off, "Low-latency mode on/off" to R.string.extra_v_game_toggle,
    "ANC / Off" to R.string.extra_v_anc_off, "Transparency / Off" to R.string.extra_v_trans_off,
    "Back to Front" to R.string.extra_v_back_front, "Front to Back" to R.string.extra_v_front_back,
    "On, shake to accept" to R.string.extra_v_shake, "On, nod to accept" to R.string.extra_v_nod,
    "Smart" to R.string.extra_v_smart, "Normal" to R.string.extra_v_normal,
)

/** Localized value as read. */
@Composable
fun extraValue(v: ExtraSetting.Value): String = when (v) {
    ExtraSetting.Value.On -> stringResource(R.string.extra_v_on)
    ExtraSetting.Value.Off -> stringResource(R.string.extra_v_off)
    is ExtraSetting.Value.Named -> VALUE_NAMES[v.name]?.let { stringResource(it) } ?: v.name
    is ExtraSetting.Value.Percent -> "${v.percent} %"
    is ExtraSetting.Value.Raw -> stringResource(R.string.extra_v_raw, v.value)
}

@Composable
fun extraGroupTitle(g: ExtraSetting.Group): String = stringResource(when (g) {
    ExtraSetting.Group.CONTROLS -> R.string.section_controls
    ExtraSetting.Group.FEATURES -> R.string.extra_group_features
    ExtraSetting.Group.HEADPHONES -> R.string.extra_group_headphones
})
