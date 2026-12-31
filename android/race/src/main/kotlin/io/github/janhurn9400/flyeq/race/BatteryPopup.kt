package io.github.janhurn9400.flyeq.race

/**
 * Whose pop-up signal counts, which battery reading to believe and when to show it. Two things prove that earbuds are
 * the user's own: the short signal names the address of a profile, or a profile's earbuds have just connected to this
 * phone. A signal alone never does, so other people's earbuds stay out. That a connection and a fresh signal belong
 * together is CAPod's idea (GPL-3.0, github.com/d4rken-org/capod).
 */
object BatteryPopup {
    /** Status signals weaker than this may come from somebody else's earbuds. In the ears or in the hand it is -60 to -30. */
    const val MIN_RSSI = -65
    /** Shown again only after the earbuds were silent this long: they keep sending while they are out of the case. */
    const val SILENCE_MS = 60_000L
    /** Without a usable battery it looks again, but not all the time. */
    const val RETRY_MS = 20_000L

    /** What the phone's Bluetooth chip compares by itself, so the app only wakes up for matching signals. */
    class Filter(val data: ByteArray, val mask: ByteArray)

    /** Only the short signal that names [address] ("aa:bb:…"). Null for anything that is no address. */
    fun ownFilter(address: String): Filter? {
        val bytes = address.split(':').map { it.toIntOrNull(16)?.takeIf { v -> it.length == 2 && v in 0..255 } ?: return null }
        if (bytes.size != 6) return null
        val data = byteArrayOf(ProximitySignal.TYPE.toByte(), 0x0F, 0, 0, 0) + bytes.map { it.toByte() }
        // The model in between is not reliable.
        val mask = ByteArray(data.size) { if (it == 3 || it == 4) 0 else -1 }
        return Filter(data, mask)
    }

    /** Any signal with a battery, for the seconds after one's own earbuds were recognised. */
    val statusFilter get() = Filter(byteArrayOf(ProximitySignal.TYPE.toByte(), 0, 1), byteArrayOf(-1, 0, -1))

    /** The addresses of the user's own earbuds, from the profiles' link ids. */
    fun addresses(profiles: List<DeviceProfile>): Set<String> =
        profiles.flatMap { it.linkIDs }.filter { it.startsWith("bt:") }.map { it.removePrefix("bt:").lowercase() }.toSet()

    fun owner(address: String?, profiles: List<DeviceProfile>): DeviceProfile? =
        address?.let { a -> profiles.firstOrNull { "bt:" + a.lowercase() in it.linkIDs.map(String::lowercase) } }

    /** The battery a signal carries, null when it says nothing trustworthy. [field]: what [SignalCheck] found out about this pair. */
    fun batteries(s: ProximitySignal, field: SignalCheck.Field? = null): ProximitySignal.Batteries? {
        // Headphones never update the 10 % steps (docs/protocol.md → "Pop-up signal").
        val coarse = s.standard?.takeIf { !s.isHeadphones }
        val b = (if (field == SignalCheck.Field.COARSE) coarse ?: s.open else s.open ?: coarse) ?: return null
        // A case that is not there or does not know its battery reports 0.
        val case = b.case?.takeIf { (it.percent ?: 0) > 0 }
        val shown = b.copy(headphones = b.headphones?.known(), left = b.left?.known(), right = b.right?.known(), case = case)
        return shown.takeIf { it.headphones != null || it.left != null || it.right != null }
    }

    private fun ProximitySignal.Level.known() = takeIf { percent != null }

    class Heard(val sender: String, val rssi: Int, val signal: ProximitySignal)

    /**
     * The reading for earbuds that were just recognised, from all signals heard since. [headphones]: over-ear or not,
     * null if unknown. Null when nothing fits, or when two senders say different things: better no pop-up than
     * somebody else's battery.
     */
    fun reading(heard: List<Heard>, headphones: Boolean?, field: SignalCheck.Field? = null): ProximitySignal.Batteries? {
        val latest = LinkedHashMap<String, ProximitySignal.Batteries>()
        for (h in heard) {
            if (h.signal.form != ProximitySignal.Form.STATUS || h.rssi < MIN_RSSI) continue
            if (headphones != null && h.signal.isHeadphones != headphones) continue
            latest[h.sender] = batteries(h.signal, field) ?: continue
        }
        return latest.values.distinct().singleOrNull()
    }

    /** What is remembered per profile between two signals. Times in milliseconds, 0 = never. */
    data class Memory(val seen: Long = 0, val tried: Long = 0, val shown: Boolean = false)

    enum class Step { SHOW, IGNORE }

    /** One's own earbuds were noticed: look for the battery and show it, or leave it. */
    fun noticed(m: Memory, now: Long): Pair<Step, Memory> {
        val silent = m.seen == 0L || now - m.seen >= SILENCE_MS || now < m.seen // the clock was set back
        val fresh = if (silent) Memory(seen = now) else m.copy(seen = now)
        if (fresh.shown || (!silent && now - fresh.tried < RETRY_MS)) return Step.IGNORE to fresh
        return Step.SHOW to fresh.copy(tried = now)
    }
}
