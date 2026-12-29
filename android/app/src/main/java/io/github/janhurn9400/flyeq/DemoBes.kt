package io.github.janhurn9400.flyeq

import io.github.janhurn9400.flyeq.race.Bes
import io.github.janhurn9400.flyeq.race.BesControl
import io.github.janhurn9400.flyeq.race.BesEQ
import io.github.janhurn9400.flyeq.race.RaceTransport
import io.github.janhurn9400.flyeq.race.TransportException
import io.github.janhurn9400.flyeq.race.hexBytes
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Debug (`--ez demoBES true`): simulated BES2600 earbuds, answering like the tester's pair on 2026-12-28.
 * `--ez demoBESForeign true`: they hold an EQ from another app.
 */
internal class DemoBes(private val scope: CoroutineScope) : RaceTransport {
    private var state = hexBytes("A5001105020100000ABD64646400000100016098")!!
    private var eq = hexBytes("A500B33202100000AC00000040000000400A00000001000000000000C0000070423333333F010000006666E6BF0000C8429A99193F01000000000030C100002C439A99193F010000000000E0C00000FA439A99193F010000009A99993E000048449A99193F01000000CDCC4C3F0080ED443333333F010000009A99993E00401C45CDCC4C3F01000000CDCC4C3E00C05A45CDCC4C3F01000000000080BF0080BB45CDCC4C3F010000000000803F00007A463333333FA0")!!
    private var backup: BesEQ.Backup? = null

    override var bes: BesControl? = newControl()
        private set
    override val isReady get() = true
    override fun write(frame: ByteArray) = throw TransportException("blocked: BES2600 demo")

    private fun newControl() = BesControl(setOf(Bes.Setting.NOISE), backup, { backup = it; true }) { delay(120); BesEQ.Reply(answer(it), true) }

    override fun attach(listener: RaceTransport.Listener) {
        if (!DemoMode.besForeign) return
        // The original is known from a first connection; since then another app sent its own EQ.
        scope.launch {
            delay(3_000)
            listener.onDisconnect()
            // Total gain right 4 dB instead of 2.
            eq = withCrc(eq.copyOf(eq.size - 1).also { it[15] = 0x80.toByte() })
            delay(500)
            bes = newControl()
            listener.onReady()
        }
    }

    private fun withCrc(b: ByteArray) = b + Bes.crc8Maxim(b).toByte()

    private fun answer(frame: ByteArray): ByteArray? = when (frame[3].toInt()) {
        0x05 -> state
        0x32 -> eq
        0x33 -> { eq = withCrc(eq.copyOf(9) + frame.copyOfRange(8, frame.size - 1)); ByteArray(0) }
        0x12 -> { state = withCrc(state.copyOf(state.size - 1).also { it[13] = frame[8] }); ByteArray(0) }
        else -> null
    }
}
