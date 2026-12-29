package io.github.janhurn9400.flyeq.race

/**
 * The colour Max headphones report about themselves (Flycc setting 27): the first model's five, then the USB-C
 * model's. The maker may have set another colour than the headphones have. Mirror of RaceKit's HeadsetColor.swift.
 */
enum class HeadsetColor(val id: String) {
    SPACE_GRAY("spaceGray"), SILVER("silver"), GREEN("green"), SKY_BLUE("skyBlue"), PINK("pink"),
    MIDNIGHT("midnight"), STARLIGHT("starlight"), BLUE("blue"), ORANGE("orange"), PURPLE("purple");

    /** The colours that name the USB-C model. */
    val isUSBC: Boolean get() = this >= MIDNIGHT

    companion object {
        const val SETTING = 27
        val usbC: List<HeadsetColor> get() = entries.filter { it.isUSBC }

        /**
         * The colour can be written: Max V3 TB with the ten colours, and only from one USB-C colour to another. Changing
         * to or from the first model's colours makes the firmware do something more, which was never tried.
         */
        fun canChange(raw: ByteArray?, info: ByteArray?): Boolean {
            if (info == null || info.size <= 7 || info.u8(1) != 0x81 || info.u8(7) and 0x40 == 0) return false
            return read(raw, info)?.isUSBC == true
        }

        fun of(id: String?): HeadsetColor? = entries.firstOrNull { it.id == id }

        /** Null when the headphones report no colour. [info]: the `0x2100/09` answer. */
        fun read(raw: ByteArray?, info: ByteArray?): HeadsetColor? {
            if (raw == null || raw.size <= SETTING || raw[0].toInt() != 0x0A) return null
            val caps = ExtraSetting.Capabilities(info)
            if (!caps.isMax) return null
            val value = raw[SETTING].toInt() and 0xFF
            // 0 is also what an unset value looks like; it counts only where the ten colours are offered (flags2 bit 6).
            if (value == 0 && (caps.flags2 ?: 0) and 0x40 == 0) return null
            return entries.getOrNull(value)
        }
    }
}
