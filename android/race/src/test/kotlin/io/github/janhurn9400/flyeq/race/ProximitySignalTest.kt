package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File

/** The pop-up signal earbuds broadcast (shared/fixtures/proximity-signals.json). */
class ProximitySignalTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "proximity-signals.json").readText()).jsonObject

    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
    private fun JsonObject.str(key: String) = this[key]?.jsonPrimitive?.content

    private fun batteries(o: JsonObject?): ProximitySignal.Batteries? {
        fun level(key: String) = o?.get(key)?.jsonArray?.let { ProximitySignal.Level(it[0].jsonPrimitive.intOrNull, it[1].jsonPrimitive.boolean) }
        return if (o == null) null else ProximitySignal.Batteries(level("headphones"), level("left"), level("right"), level("case"))
    }

    @Test fun decodes() {
        for (e in fixture["signals"]!!.jsonArray) {
            val o = e.jsonObject
            val note = o.str("note")!!
            val s = ProximitySignal.parse(bytes(o.str("hex")!!)) ?: throw AssertionError("$note: not recognised")
            assertEquals(note, o.str("form"), s.form.name)
            assertEquals(note, o["model"]?.jsonPrimitive?.int, s.model)
            assertEquals(note, o.str("address"), s.address)
            assertEquals(note, o.str("lid"), s.lid?.name)
            assertEquals("$note, standard", batteries(o["standard"]?.jsonObject), s.standard)
            assertEquals("$note, open", batteries(o["open"]?.jsonObject), s.open)
            o.str("masked")?.let { assertEquals(note, it, s.maskedHex()) }
        }
    }

    @Test fun ignoresEverythingElse() {
        assertNull(ProximitySignal.parse(null))
        for (e in fixture["ignored"]!!.jsonArray) assertNull(e.toString(), ProximitySignal.parse(bytes(e.jsonPrimitive.content)))
    }

    /** Broadcasts come from anybody: cut or odd data must never throw. */
    @Test fun survivesAnyLength() {
        for (length in 0..40) for (declared in 0..40) for (first in 0..1) {
            val d = ByteArray(length) { if (it == 0) 7 else if (it == 1) declared.toByte() else if (it == 2) first.toByte() else 0x55 }
            ProximitySignal.parse(d)?.maskedHex()
        }
    }

    @Test fun masksTheAddress() {
        val masked = ProximitySignal.maskAddress("02:00:00:AA:BB:CC")
        assertEquals("··:··:··:··:BB:CC", masked)
        assertFalse(masked.contains("AA"))
    }
}
