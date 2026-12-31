package io.github.janhurn9400.flyeq.race

/**
 * Earbuds in pairing mode right next to the phone that it does not know yet. They introduce themselves with the short
 * pop-up signal ([ProximitySignal.Form.SHORT]), which names the address to pair with. Everybody's earbuds send it, also
 * genuine ones, so it only counts when it is very strong and comes again and again. What they really are only shows once they are
 * connected: the signal names the model they imitate (docs/protocol.md → "New earbuds nearby").
 */
object Introduction {
    /** Next to the phone or in the hand, not on the next seat. */
    const val MIN_RSSI = -55
    /** Outside pairing mode only single signals were heard; in it, about four a second. */
    const val MIN_COUNT = 3
    /** The same earbuds are not offered again for a day. */
    const val AGAIN_MS = 24 * 60 * 60_000L
    private const val REMEMBERED = 20

    /** Every short signal, whoever sends it. */
    val filter get() = BatteryPopup.Filter(byteArrayOf(ProximitySignal.TYPE.toByte(), 0x0F, 0), byteArrayOf(-1, -1, -1))

    /** [model]: the one they imitate, null when the signal names none FlyEQ knows. */
    data class Found(val address: String, val model: String?, val headphones: Boolean, val shape: EarbudShape)

    /** The nearest pair that is close enough. [known]: paired, added or offered already. */
    fun find(heard: List<BatteryPopup.Heard>, known: (String) -> Boolean): Found? =
        heard.filter { it.signal.address != null && it.rssi >= MIN_RSSI }.groupBy { it.signal.address!! }
            .filter { (address, signals) -> signals.size >= MIN_COUNT && !known(address) }
            .maxByOrNull { (_, signals) -> signals.map { it.rssi }.average() }
            ?.let { (address, signals) ->
                val s = signals.groupBy { it.signal.model }.values.maxBy { it.size }.first().signal
                Found(address, s.modelName, s.isHeadphones, when (s.modelName?.first()) {
                    '1', '2', '3', '4' -> EarbudShape.OPEN
                    else -> if (s.modelName?.startsWith("Pro 3") == true) EarbudShape.PRO_3 else EarbudShape.PRO_2
                })
            }

    // Only a short code of an address is kept: enough to know it again, and it does not name anybody's earbuds.
    private fun code(address: String) = "%08x".format(address.lowercase().hashCode())

    private fun entries(memory: String?, now: Long) = memory.orEmpty().split(',').mapNotNull { e ->
        e.split(':').takeIf { it.size == 2 }?.let { (c, t) -> t.toLongOrNull()?.let { c to it } }
    }.filter { (_, t) -> now - t in 0 until AGAIN_MS }

    fun wasOffered(memory: String?, address: String, now: Long) = entries(memory, now).any { it.first == code(address) }

    /** [memory] with this offer; old ones drop out. */
    fun offered(memory: String?, address: String, now: Long): String =
        (entries(memory, now).filter { it.first != code(address) } + (code(address) to now)).takeLast(REMEMBERED).joinToString(",") { "${it.first}:${it.second}" }
}
