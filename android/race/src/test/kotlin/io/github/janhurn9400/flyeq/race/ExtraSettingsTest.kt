package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Read-only settings against shared/fixtures/extra-settings.json (from tools/make_extra_settings_fixture.py). */
class ExtraSettingsTest {
    @Test fun sharedCases() {
        val cases = Fixtures.json("extra-settings.json").getValue("cases").jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 5)
        for (c in cases) {
            val info = c["info"]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content?.let(::hex)
            val got = ExtraSetting.read(hex(c.getValue("settings").jsonPrimitive.content), info).map { listOf(it.setting.key, it.text) }
            val want = c.getValue("expect").jsonArray.map { r -> r.jsonArray.map { it.jsonPrimitive.content } }
            assertEquals(c.getValue("label").jsonPrimitive.content, want, got)
        }
    }

    /** Only the four feature toggles may be writable, and only with their bytes; every other id stays out of the allowlist. */
    @Test fun onlyTheFourTogglesAreWritable() {
        for (s in ExtraSetting.entries) {
            assertNull(s.key, BudsOption.entries.firstOrNull { it.raw == s.index })
            val frame = RaceFrame.encode(RaceType.COMMAND, 0x2100, byteArrayOf(VendorSub.SET.toByte(), s.index.toByte(), 0, 0, 1))
            assertEquals(s.key, s in ExtraSetting.TOGGLES, OutgoingGuard.check(frame).allowed)
        }
    }
}
