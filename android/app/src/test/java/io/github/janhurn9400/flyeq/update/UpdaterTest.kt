package io.github.janhurn9400.flyeq.update

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UpdaterTest {
    @Test fun comparesVersionsNumerically() {
        assertTrue(Updater.isNewer("0.7.0", current = "0.6.0"))
        assertTrue(Updater.isNewer("0.6.10", current = "0.6.9"))
        assertTrue(Updater.isNewer("1.0", current = "0.9.9"))
        assertFalse(Updater.isNewer("0.6.0", current = "0.6.0"))
        assertFalse(Updater.isNewer("0.6", current = "0.6.0"))
        assertFalse(Updater.isNewer("0.5.9", current = "0.6.0"))
        assertEquals(0, Updater.compare("0.7.0-beta", "0.7.0"))
    }

    @Test fun findsTheHashForTheApk() {
        val hash = "a".repeat(64)
        val listing = "${"b".repeat(64)}  FlyEQ-0.6.0.dmg\n$hash  FlyEQ-0.6.0.apk\n${"c".repeat(64)} *FlyEQ-0.6.0.ipa\n"
        assertEquals(hash, Updater.sumFor(listing, "FlyEQ-0.6.0.apk"))
        assertEquals("c".repeat(64), Updater.sumFor(listing, "FlyEQ-0.6.0.ipa"))
        assertNull(Updater.sumFor(listing, "FlyEQ-0.7.0.apk"))
        assertNull(Updater.sumFor("short  FlyEQ-0.6.0.apk", "FlyEQ-0.6.0.apk"))
        assertNull(Updater.sumFor(listing, null))
    }
}
