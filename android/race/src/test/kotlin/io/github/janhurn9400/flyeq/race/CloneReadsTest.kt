package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Huilian and HR read-only decoding, same vectors as RaceKit (shared/fixtures/clone-reads.json). */
class CloneReadsTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "clone-reads.json").readText()).jsonObject
    private val huilian = fixture["huilian"]!!.jsonObject
    private val hr = fixture["hr"]!!.jsonObject

    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
    private fun JsonObject.int(key: String) = this[key]?.takeIf { it !is JsonNull }?.jsonPrimitive?.intOrNull
    private fun JsonObject.str(key: String) = this[key]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content
    private fun JsonObject.bool(key: String) = this[key]?.takeIf { it !is JsonNull }?.jsonPrimitive?.booleanOrNull

    private fun check(level: CloneBatteryLevel, pct: Int?, charging: Boolean?, note: String) {
        assertEquals("$note percent", pct, level.percent)
        if (pct != null) assertEquals("$note charging", charging ?: false, level.charging)
    }

    @Test fun huilianGuard() {
        for (f in huilian["allowedFrames"]!!.jsonArray) assertTrue(Huilian.Guard.check(bytes(f.jsonPrimitive.content)))
        for (f in huilian["blockedFrames"]!!.jsonArray) {
            assertFalse(f.jsonPrimitive.content, Huilian.Guard.check(bytes(f.jsonPrimitive.content)))
        }
    }

    @Test fun huilianReplies() {
        for (r in huilian["replies"]!!.jsonArray.map { it.jsonObject }) {
            val payload = Huilian.ReplyReader().feed(bytes(r.str("stream")!!), r["cmd"]!!.jsonPrimitive.int)
            val expected = r.str("payload")?.let(::bytes)
            if (expected == null) assertEquals(null, payload) else assertArrayEquals(expected, payload)
            r.str("text")?.let { assertEquals(it, Huilian.describe(r["cmd"]!!.jsonPrimitive.int, payload!!)) }
        }
    }

    @Test fun huilianBatteryAndNoise() {
        for (b in huilian["battery"]!!.jsonArray.map { it.jsonObject }) {
            val p = b.str("payload")!!
            val d = Huilian.battery(bytes(p))!!
            check(d.left, b.int("left"), b.bool("leftCharging"), "$p left")
            check(d.right, b.int("right"), b.bool("rightCharging"), "$p right")
            check(d.case, b.int("case"), b.bool("caseCharging"), "$p case")
        }
        for (a in huilian["anc"]!!.jsonArray.map { it.jsonObject }) {
            assertEquals(a.toString(), a.str("mode"), Huilian.noiseMode(byteArrayOf(a.int("byte")!!.toByte()))?.id)
        }
    }

    @Test fun hrAnswers() {
        assertArrayEquals(bytes(hr.str("readStatus")!!), HR.READ_STATUS)
        for (f in hr["blockedFrames"]!!.jsonArray) assertFalse(HR.Guard.check(bytes(f.jsonPrimitive.content)))
        for (a in hr["answers"]!!.jsonArray.map { it.jsonObject }) {
            val keys = HR.parse(a.str("text")!!)
            assertEquals(a["keys"]!!.jsonObject.mapValues { it.value.jsonPrimitive.content }, keys)
            assertEquals(a.bool("isHR"), HR.isHR(keys))
            assertEquals(a.str("version"), HR.version(keys))
            assertEquals(a.bool("ancSelection"), HR.hasNoiseSelection(keys))
            assertEquals(a.str("anc"), keys["CE"]?.toIntOrNull()?.let(HR::noiseMode)?.id)
            assertEquals(a.int("eqPreset"), keys["CH"]?.let(HR::eqPreset))
        }
    }

    @Test fun hrBatteryNoiseEq() {
        for (b in hr["battery"]!!.jsonArray.map { it.jsonObject }) {
            val raw = b.str("raw")!!
            val d = HR.parseBattery(raw)
            val c = b["charging"]!!.jsonObject
            check(d.left, b.int("left"), c.bool("left"), "$raw left")
            check(d.right, b.int("right"), c.bool("right"), "$raw right")
            check(d.case, b.int("case"), c.bool("case"), "$raw case")
        }
        for (a in hr["anc"]!!.jsonArray.map { it.jsonObject }) assertEquals(a.str("mode"), HR.noiseMode(a.int("code")!!)?.id)
        for (e in hr["eq"]!!.jsonArray.map { it.jsonObject }) assertEquals(e.toString(), e.int("preset"), HR.eqPreset(e.str("raw")!!))
    }
}
