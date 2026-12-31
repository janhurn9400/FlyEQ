package io.github.janhurn9400.flyeq.ui

import androidx.annotation.StringRes
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.ui.model.GuideScene
import io.github.janhurn9400.flyeq.ui.model.GuideScene.Control
import kotlin.math.max

/**
 * The step-by-step guides on the help page. How long to hold which button was tried out on the maintainer's Max V3 TB; no
 * manual says it (docs/protocol.md, "Buttons of the Max V3 TB"). Mirror of HelpGuide.swift.
 */
internal enum class HelpGuide(@param:StringRes val title: Int, @param:StringRes val purpose: Int, val origin: HelpOrigin, val steps: List<Step>) {
    RESTART(R.string.hg_restart, R.string.hg_restart_for, HelpOrigin.OWNERS, listOf(
        Step(R.string.hg_restart_1, R.string.hg_restart_1_d, Picture.IntoCase, 20),
        Step(R.string.hg_restart_2, R.string.hg_restart_2_d, Picture.OutOfCase))),
    RESET(R.string.hg_reset, R.string.hg_reset_for, HelpOrigin.EXPERIENCE, listOf(
        Step(R.string.hg_reset_1, R.string.hg_reset_1_d, Picture.Hold(listOf(Control.BUTTON, Control.CROWN)), 10),
        Step(R.string.hg_reset_2, R.string.hg_reset_2_d, Picture.Whole),
        Step(R.string.hg_reset_3, R.string.hg_reset_3_d, Picture.IntoCase))),
    PAIRING(R.string.hg_pairing, R.string.hg_pairing_for, HelpOrigin.EXPERIENCE, listOf(
        Step(R.string.hg_pairing_1, R.string.hg_pairing_1_d, Picture.Hold(listOf(Control.BUTTON)), 5),
        Step(R.string.hg_pairing_2, R.string.hg_pairing_2_d, Picture.Whole))),
    RECONNECT(R.string.hg_reconnect, R.string.hg_reconnect_for, HelpOrigin.EXPERIENCE, listOf(
        Step(R.string.hg_reconnect_1, R.string.hg_reconnect_1_d, Picture.Devices(Device.OFF, Device.WAITING)),
        Step(R.string.hg_reconnect_2, R.string.hg_reconnect_2_d, Picture.Devices(Device.OFF, Device.REMOVED)),
        Step(R.string.hg_reconnect_3, R.string.hg_reconnect_3_d, Picture.Hold(listOf(Control.BUTTON, Control.CROWN)), 10),
        Step(R.string.hg_reconnect_4, R.string.hg_reconnect_4_d, Picture.Devices(Device.OFF, Device.CONNECTED)),
        Step(R.string.hg_reconnect_5, R.string.hg_reconnect_5_d, Picture.Devices(Device.CONNECTED, Device.CONNECTED)))),
    FIT(R.string.hg_fit, R.string.hg_fit_for, HelpOrigin.EXPERIENCE, listOf(
        Step(R.string.hg_fit_1, R.string.hg_fit_1_d, Picture.SlideIn),
        Step(R.string.hg_fit_2, R.string.hg_fit_2_d, Picture.PressOn)));

    /** [seconds]: something to hold or wait for that FlyEQ counts along. */
    class Step(@param:StringRes val title: Int, @param:StringRes val text: Int, val picture: Picture, val seconds: Int? = null)

    sealed interface Picture {
        /** On their way into the case, or out of it. */
        data object IntoCase : Picture
        data object OutOfCase : Picture
        /** Close to the ear cup with the controls; what is held lights up. */
        data class Hold(val controls: List<Control>) : Picture
        data object Whole : Picture
        data object SlideIn : Picture
        data object PressOn : Picture
        /** The two devices around the headphones: what is on and connected. */
        data class Devices(val computer: Device, val phone: Device) : Picture
    }

    enum class Device { OFF, REMOVED, WAITING, CONNECTED }
}

/**
 * Everything that moves in a guide's picture, as numbers. [near] to [pressed]: see [GuideScene]. [way]: see `CaseScene.way`; the
 * rest is 0 meanwhile. [devices]: the headphones step back between the two devices. [glow]: the held controls light up.
 */
internal data class GuidePose(val near: Float = 0f, val slid: Float = 0f, val worn: Float = 0f, val pressed: Float = 0f,
                              val way: Float = 0f, val devices: Float = 0f, val glow: Float = 0f) {
    fun toward(to: GuidePose, t: Float): GuidePose {
        fun at(a: Float, b: Float) = a + (b - a) * t
        return GuidePose(at(near, to.near), at(slid, to.slid), at(worn, to.worn), at(pressed, to.pressed), at(way, to.way),
            at(devices, to.devices), at(glow, to.glow))
    }
}

/**
 * The way from any pose to a step's picture, one leg after the other. A function of time instead of one animation per number: a
 * step can be left halfway, and the next way has to start exactly there.
 */
internal class GuidePath(private val from: GuidePose, picture: HelpGuide.Picture) {
    private class Leg(val to: GuidePose, val seconds: Float, val runsOut: Boolean)

    private val legs = mutableListOf<Leg>()

    init {
        var now = from
        fun go(seconds: Float, runsOut: Boolean = false, to: GuidePose) {
            if (to == now) return
            now = to
            legs += Leg(to, seconds, runsOut)
        }
        fun rest(seconds: Float) { legs += Leg(now, seconds, false) }

        // The light first: it belongs to where they are now.
        go(0.2f, to = now.copy(glow = 0f))
        if (picture == HelpGuide.Picture.IntoCase || picture == HelpGuide.Picture.OutOfCase) {
            go(1.1f, to = GuidePose(way = now.way))
            if (picture == HelpGuide.Picture.IntoCase) {
                if (now.way == 0f) rest(0.4f)
                go(max(1.5f, 6 * (1 - now.way)), runsOut = true, to = now.copy(way = 1f))
            } else go(1 + 2.5f * now.way, to = now.copy(way = 0f))
        } else {
            // Out of the case before anything else.
            go(0.6f + 1.4f * now.way, to = now.copy(way = 0f))
            when (picture) {
                // The light comes on while the last bit of the way runs out, not after it.
                is HelpGuide.Picture.Hold -> go(0.35f + 1.25f * (1 - now.near), to = GuidePose(near = 1f, glow = 1f))
                is HelpGuide.Picture.Devices -> go(1.2f, to = GuidePose(devices = 1f))
                HelpGuide.Picture.SlideIn -> {
                    go(1.1f, to = GuidePose(slid = -1f))
                    rest(0.5f)
                    go(1.4f, to = now.copy(slid = 1f))
                }
                HelpGuide.Picture.PressOn -> {
                    go(1.6f, to = GuidePose(slid = 1f, worn = 1f))
                    repeat(3) {
                        rest(0.6f)
                        go(0.9f, to = now.copy(pressed = 1f))
                        rest(0.7f)
                        go(0.9f, to = now.copy(pressed = 0f))
                    }
                }
                else -> go(1.2f, to = GuidePose())
            }
        }
    }

    val end get() = legs.lastOrNull()?.to ?: from
    val seconds get() = legs.sumOf { it.seconds.toDouble() }.toFloat()

    fun at(seconds: Float): GuidePose {
        var t = seconds
        var pose = from
        for (leg in legs) {
            if (t < leg.seconds) {
                val x = (t / leg.seconds).coerceAtLeast(0f)
                // Soft at both ends, or running out for long like the case closing.
                return pose.toward(leg.to, if (leg.runsOut) 1 - (1 - x) * (1 - x) * (1 - 0.35f * x * (1 - x)) else x * x * x * (10 - 15 * x + 6 * x * x))
            }
            t -= leg.seconds
            pose = leg.to
        }
        return pose
    }
}
