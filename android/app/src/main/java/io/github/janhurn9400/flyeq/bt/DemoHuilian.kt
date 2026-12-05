package io.github.janhurn9400.flyeq.bt

import io.github.janhurn9400.flyeq.race.Huilian
import io.github.janhurn9400.flyeq.race.UnknownDevice
import kotlinx.coroutines.delay

/**
 * Debug only (`--ez demoHuilian true`): simulated Huilian earbuds for the report on unknown earbuds, to check the
 * "Huilian earbuds detected" path and the read test without hardware. No Bluetooth involved. The answers follow
 * OpenHuilian's examples (H3Pro Max3, 377H3); frames still go through [Huilian.Guard] and [Huilian.ReplyReader].
 */
object DemoHuilian {
    const val ADDRESS = "demo-huilian"

    val device: UnknownDevice = UnknownDevice.fromAndroid(
        name = "H3Pro Max3 (Demo)", connected = true, deviceClass = 0x240404, type = 3,
        uuids = listOf("110B", "111E", "1101", Huilian.AAP_UUID),
    )

    /** Simulated buds: answers `C0 <cmd> <len> <payload>` plus one trailing byte, as StarFun expects. */
    private fun answer(frame: ByteArray): ByteArray? {
        val payload = when (frame[1].toInt() and 0xFF) {
            0x03 -> "377H3".toByteArray()
            0x05 -> "26070617166".toByteArray()
            0x09 -> byteArrayOf(80, 75, 0xFF.toByte()) // case not reported (0xFF)
            0x59 -> byteArrayOf(1)
            else -> return null
        }
        return byteArrayOf(0xC0.toByte(), frame[1], payload.size.toByte()) + payload + byteArrayOf(0x00)
    }

    suspend fun probe(): List<SppLink.ProbeAnswer> = Huilian.probeReads.map { (cmd, label) ->
        val frame = Huilian.readFrame(cmd)
        check(Huilian.Guard.check(frame))
        delay(400)
        val raw = answer(frame)
        SppLink.ProbeAnswer(cmd, label, raw, raw?.let { Huilian.ReplyReader().feed(it, cmd) })
    }
}
