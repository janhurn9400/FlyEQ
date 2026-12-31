package io.github.janhurn9400.flyeq.ui

import androidx.annotation.StringRes
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.RotateLeft
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.rounded.Battery2Bar
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.CallToAction
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.Contrast
import androidx.compose.material.icons.rounded.Equalizer
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Groups
import androidx.compose.material.icons.rounded.Hearing
import androidx.compose.material.icons.rounded.Lightbulb
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material.icons.rounded.SignalWifiBad
import androidx.compose.material.icons.rounded.Speaker
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.TouchApp
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.ui.graphics.vector.ImageVector
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.HelpTopic

/**
 * What the help page says about each topic. Rules for new texts: no promises, nothing taken over from Apple's own help without
 * having seen it on clones, and "unknown" where the cause is unknown. Mirror of HelpTopics.swift.
 */
internal class HelpTip(@param:StringRes val text: Int, val origin: HelpOrigin, val action: Action? = null) {
    sealed interface Action {
        data class Guide(val guide: HelpGuide) : Action
        data object Compare : Action
        data object Describe : Action
        /** A page of the app, as in HomeScreen's back stack. */
        data class Page(val page: String) : Action
        /** A page of AirReps Studio, for what FlyEQ cannot check or change. Never a link to one firmware. */
        data class Studio(val page: String) : Action
    }
}

internal const val STUDIO_URL = "https://studio.airpodsreplicas.com/"

/** Where a tip comes from. It stands under every one of them, so nobody takes an experience for a promise. */
internal enum class HelpOrigin(@param:StringRes val title: Int, val icon: ImageVector) {
    EXPERIENCE(R.string.hp_from_experience, Icons.Rounded.Person),
    OWNERS(R.string.hp_from_owners, Icons.Rounded.Groups),
    GENERAL(R.string.hp_from_general, Icons.Rounded.Lightbulb),
    READ(R.string.hp_from_read, Icons.Rounded.Sensors),
}

internal enum class HelpGroup(@param:StringRes val title: Int, vararg val topics: HelpTopic) {
    SOUND(R.string.hp_g_sound, HelpTopic.TONE, HelpTopic.ODD_BASS, HelpTopic.WEAK_SEAL, HelpTopic.ONE_SIDE, HelpTopic.NOISE, HelpTopic.QUIET, HelpTopic.MICROPHONE, HelpTopic.DELAY),
    CONNECTION(R.string.hp_g_connection, HelpTopic.PAIRING, HelpTopic.DROPOUTS, HelpTopic.SWITCHING, HelpTopic.POPUP, HelpTopic.I_CLOUD),
    CONTROLS(R.string.hp_g_controls, HelpTopic.DEAD_BUTTONS, HelpTopic.CROWN_DIRECTION, HelpTopic.PAUSING, HelpTopic.EQ_GONE),
    POWER(R.string.hp_g_power, HelpTopic.BATTERY, HelpTopic.CHARGING, HelpTopic.SLEEP),
}

@get:StringRes
internal val HelpTopic.title: Int get() = when (this) {
    HelpTopic.TONE -> R.string.ht_tone
    HelpTopic.ODD_BASS -> R.string.ht_odd_bass
    HelpTopic.WEAK_SEAL -> R.string.ht_weak_seal
    HelpTopic.ONE_SIDE -> R.string.ht_one_side
    HelpTopic.NOISE -> R.string.ht_noise
    HelpTopic.QUIET -> R.string.ht_quiet
    HelpTopic.MICROPHONE -> R.string.ht_microphone
    HelpTopic.DELAY -> R.string.ht_delay
    HelpTopic.PAIRING -> R.string.ht_pairing
    HelpTopic.DROPOUTS -> R.string.ht_dropouts
    HelpTopic.SWITCHING -> R.string.ht_switching
    HelpTopic.POPUP -> R.string.ht_popup
    HelpTopic.I_CLOUD -> R.string.ht_i_cloud
    HelpTopic.DEAD_BUTTONS -> R.string.ht_dead_buttons
    HelpTopic.CROWN_DIRECTION -> R.string.ht_crown_direction
    HelpTopic.PAUSING -> R.string.ht_pausing
    HelpTopic.BATTERY -> R.string.ht_battery
    HelpTopic.CHARGING -> R.string.ht_charging
    HelpTopic.SLEEP -> R.string.ht_sleep
    HelpTopic.EQ_GONE -> R.string.ht_eq_gone
}

internal val HelpTopic.icon: ImageVector get() = when (this) {
    HelpTopic.TONE -> Icons.Rounded.Tune
    HelpTopic.ODD_BASS -> Icons.Rounded.Speaker
    HelpTopic.WEAK_SEAL -> Icons.Rounded.Hearing
    HelpTopic.ONE_SIDE -> Icons.Rounded.Contrast
    HelpTopic.NOISE -> Icons.Rounded.GraphicEq
    HelpTopic.QUIET -> Icons.AutoMirrored.Rounded.VolumeOff
    HelpTopic.MICROPHONE -> Icons.Rounded.Mic
    HelpTopic.DELAY -> Icons.Rounded.Schedule
    HelpTopic.PAIRING -> Icons.Rounded.Link
    HelpTopic.DROPOUTS -> Icons.Rounded.SignalWifiBad
    HelpTopic.SWITCHING -> Icons.Rounded.SwapHoriz
    HelpTopic.POPUP -> Icons.Rounded.CallToAction
    HelpTopic.I_CLOUD -> Icons.Rounded.Cloud
    HelpTopic.DEAD_BUTTONS -> Icons.Rounded.TouchApp
    HelpTopic.CROWN_DIRECTION -> Icons.AutoMirrored.Rounded.RotateLeft
    HelpTopic.PAUSING -> Icons.Rounded.Pause
    HelpTopic.BATTERY -> Icons.Rounded.Battery2Bar
    HelpTopic.CHARGING -> Icons.Rounded.Bolt
    HelpTopic.SLEEP -> Icons.Rounded.Bedtime
    HelpTopic.EQ_GONE -> Icons.Rounded.Equalizer
}

internal val HelpTopic.tips: List<HelpTip> get() {
    fun tip(text: Int, origin: HelpOrigin, action: HelpTip.Action? = null) = HelpTip(text, origin, action)
    return when (this) {
        HelpTopic.TONE -> listOf(
            tip(R.string.ht_tone_1, HelpOrigin.GENERAL, HelpTip.Action.Describe),
            tip(R.string.ht_tone_2, HelpOrigin.GENERAL, HelpTip.Action.Guide(HelpGuide.FIT)),
        )
        HelpTopic.ODD_BASS -> listOf(
            tip(R.string.ht_odd_bass_1, HelpOrigin.EXPERIENCE, HelpTip.Action.Page("settings:ADVANCED")),
            tip(R.string.ht_odd_bass_2, HelpOrigin.GENERAL),
            tip(R.string.ht_odd_bass_3, HelpOrigin.GENERAL, HelpTip.Action.Guide(HelpGuide.FIT)),
        )
        HelpTopic.WEAK_SEAL -> listOf(
            tip(R.string.ht_weak_seal_1, HelpOrigin.EXPERIENCE, HelpTip.Action.Guide(HelpGuide.FIT)),
            tip(R.string.ht_weak_seal_2, HelpOrigin.GENERAL),
            tip(R.string.ht_weak_seal_3, HelpOrigin.GENERAL),
        )
        HelpTopic.ONE_SIDE -> listOf(
            tip(R.string.ht_one_side_1, HelpOrigin.READ, HelpTip.Action.Compare),
            tip(R.string.ht_one_side_2, HelpOrigin.EXPERIENCE),
            tip(R.string.ht_one_side_3, HelpOrigin.GENERAL, HelpTip.Action.Studio("?goal=broken")),
        )
        HelpTopic.NOISE -> listOf(
            tip(R.string.ht_noise_1, HelpOrigin.GENERAL),
            tip(R.string.ht_noise_2, HelpOrigin.GENERAL, HelpTip.Action.Studio("?goal=broken")),
            tip(R.string.ht_noise_3, HelpOrigin.GENERAL),
        )
        HelpTopic.QUIET -> listOf(
            tip(R.string.ht_quiet_1, HelpOrigin.GENERAL),
            tip(R.string.ht_quiet_2, HelpOrigin.GENERAL),
            tip(R.string.ht_quiet_3, HelpOrigin.GENERAL),
        )
        HelpTopic.MICROPHONE -> listOf(
            tip(R.string.ht_microphone_1, HelpOrigin.GENERAL),
            tip(R.string.ht_microphone_2, HelpOrigin.GENERAL),
            tip(R.string.ht_microphone_3, HelpOrigin.GENERAL, HelpTip.Action.Studio("?goal=broken")),
        )
        HelpTopic.DELAY -> listOf(
            tip(R.string.ht_delay_1, HelpOrigin.GENERAL),
            tip(R.string.ht_delay_2, HelpOrigin.GENERAL),
        )
        HelpTopic.PAIRING -> listOf(
            tip(R.string.ht_pairing_1, HelpOrigin.EXPERIENCE, HelpTip.Action.Guide(HelpGuide.RECONNECT)),
            tip(R.string.ht_pairing_2, HelpOrigin.EXPERIENCE, HelpTip.Action.Guide(HelpGuide.PAIRING)),
            tip(R.string.ht_pairing_3, HelpOrigin.OWNERS, HelpTip.Action.Studio("?goal=pair")),
        )
        HelpTopic.DROPOUTS -> listOf(
            tip(R.string.ht_dropouts_1, HelpOrigin.GENERAL),
            tip(R.string.ht_dropouts_2, HelpOrigin.GENERAL, HelpTip.Action.Guide(HelpGuide.RESTART)),
            tip(R.string.ht_dropouts_3, HelpOrigin.GENERAL, HelpTip.Action.Studio("?goal=broken")),
        )
        HelpTopic.SWITCHING -> listOf(
            tip(R.string.ht_switching_1, HelpOrigin.GENERAL),
            tip(R.string.ht_switching_2, HelpOrigin.EXPERIENCE, HelpTip.Action.Guide(HelpGuide.RECONNECT)),
        )
        HelpTopic.POPUP -> listOf(
            tip(R.string.ht_popup_1, HelpOrigin.GENERAL, HelpTip.Action.Page("settings:POPUP")),
            tip(R.string.ht_popup_2, HelpOrigin.OWNERS, HelpTip.Action.Studio("?goal=popup")),
            tip(R.string.ht_popup_3, HelpOrigin.GENERAL, HelpTip.Action.Guide(HelpGuide.PAIRING)),
        )
        HelpTopic.I_CLOUD -> listOf(
            tip(R.string.ht_i_cloud_1, HelpOrigin.GENERAL, HelpTip.Action.Studio("?tab=help")),
            tip(R.string.ht_i_cloud_2, HelpOrigin.OWNERS),
            tip(R.string.ht_i_cloud_3, HelpOrigin.EXPERIENCE),
        )
        HelpTopic.DEAD_BUTTONS -> listOf(
            tip(R.string.ht_dead_buttons_1, HelpOrigin.OWNERS, HelpTip.Action.Guide(HelpGuide.RESTART)),
            tip(R.string.ht_dead_buttons_2, HelpOrigin.EXPERIENCE, HelpTip.Action.Guide(HelpGuide.RESET)),
        )
        HelpTopic.CROWN_DIRECTION -> listOf(
            tip(R.string.ht_crown_direction_1, HelpOrigin.READ),
            tip(R.string.ht_crown_direction_2, HelpOrigin.GENERAL, HelpTip.Action.Studio("?tab=help")),
        )
        HelpTopic.PAUSING -> listOf(
            tip(R.string.ht_pausing_1, HelpOrigin.GENERAL),
            tip(R.string.ht_pausing_2, HelpOrigin.GENERAL, HelpTip.Action.Guide(HelpGuide.FIT)),
            tip(R.string.ht_pausing_3, HelpOrigin.OWNERS, HelpTip.Action.Guide(HelpGuide.RESTART)),
        )
        HelpTopic.BATTERY -> listOf(
            tip(R.string.ht_battery_1, HelpOrigin.READ, HelpTip.Action.Page("battery")),
            tip(R.string.ht_battery_2, HelpOrigin.GENERAL),
            tip(R.string.ht_battery_3, HelpOrigin.EXPERIENCE, HelpTip.Action.Guide(HelpGuide.RESTART)),
            tip(R.string.ht_battery_4, HelpOrigin.GENERAL),
        )
        HelpTopic.CHARGING -> listOf(
            tip(R.string.ht_charging_1, HelpOrigin.GENERAL),
            tip(R.string.ht_charging_2, HelpOrigin.GENERAL, HelpTip.Action.Studio("?goal=broken")),
        )
        HelpTopic.SLEEP -> listOf(
            tip(R.string.ht_sleep_1, HelpOrigin.EXPERIENCE, HelpTip.Action.Guide(HelpGuide.RESTART)),
            tip(R.string.ht_sleep_2, HelpOrigin.EXPERIENCE),
        )
        HelpTopic.EQ_GONE -> listOf(
            tip(R.string.ht_eq_gone_1, HelpOrigin.EXPERIENCE),
            tip(R.string.ht_eq_gone_2, HelpOrigin.GENERAL),
        )
    }
}
