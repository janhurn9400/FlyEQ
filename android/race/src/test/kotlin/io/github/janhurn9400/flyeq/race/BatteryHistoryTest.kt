package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.double
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Battery log analysis, same vectors as RaceKit (shared/fixtures/battery-history.json, from tools/make_battery_fixture.py). */
class BatteryHistoryTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "battery-history.json").readText()).jsonObject

    private fun close(msg: String, expected: Double?, actual: Double?) {
        if (expected == null || actual == null) assertEquals(msg, expected, actual)
        else assertEquals(msg, expected, actual, 1e-9)
    }

    private fun JsonObject.num(key: String): Double? = (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.doubleOrNull

    @Test fun matchesFixture() {
        val cases = fixture["cases"]!!.jsonArray.map { it.jsonObject }
        assertEquals(6, cases.size)
        for (c in cases) {
            val name = c["name"]!!.jsonPrimitive.content
            val h = BatteryHistory(BatterySample.listFromJson(c["samples"]!!.jsonArray))
            val e = c["expect"]!!.jsonObject
            for (side in listOf(BatteryHistory.Side.LEFT, BatteryHistory.Side.RIGHT)) {
                val key = side.key
                val drains = e["drains"]!!.jsonObject[key]!!.jsonArray.map {
                    val d = it.jsonObject
                    BatteryHistory.Drain(d["start"]!!.jsonPrimitive.double, d["end"]!!.jsonPrimitive.double,
                        d["percent"]!!.jsonPrimitive.int, (d["noise"] as? JsonPrimitive)?.intOrNull)
                }
                assertEquals("$name $key drains", drains, h.drains(side))
                close("$name $key rate", e["minutesPerPercent"]!!.jsonObject.num(key), h.minutesPerPercent(side))
                close("$name $key ANC rate", e["minutesPerPercentANC"]!!.jsonObject.num(key),
                    h.minutesPerPercent(side, NoiseControl.ANC.raw))
                close("$name $key full charge", e["fullCharge"]!!.jsonObject.num(key), h.fullCharge(side))
                close("$name $key health", e["health"]!!.jsonObject.num(key), h.healthChange(side))
                val weekly = h.weeklyFullCharge(side)
                val expected = e["weekly"]!!.jsonObject[key]!!.jsonArray.map { it.jsonArray }
                assertEquals("$name $key weeks", expected.size, weekly.size)
                for ((w, x) in weekly.zip(expected)) {
                    close("$name $key week time", x[0].jsonPrimitive.double, w.time)
                    close("$name $key week hours", x[1].jsonPrimitive.double, w.hours)
                }
                close("$name $key cycles", e["cycles"]!!.jsonObject.num(key), h.chargeCycles(side))
            }
            val r = e["remaining"]!!.jsonObject
            close("$name remaining", r.num("seconds"),
                h.remaining(r.num("left")?.toInt(), r.num("right")?.toInt(), r.num("noise")?.toInt()))
            assertEquals("$name own rate", r["modeSpecific"]!!.jsonPrimitive.content.toBoolean(),
                h.rate(BatteryHistory.Side.LEFT, r.num("noise")?.toInt())?.modeSpecific ?: false)
        }
    }

    @Test fun recordKeepsChangesAndHeartbeats() {
        val record = fixture["record"]!!.jsonObject
        val h = BatteryHistory()
        for (p in record["pushes"]!!.jsonArray) h.record(BatterySample.fromJson(p.jsonObject))
        assertEquals(record["keptTimes"]!!.jsonArray.map { it.jsonPrimitive.double }, h.samples.map { it.time })
    }

    @Test fun recordForgetsOldSamples() {
        val h = BatteryHistory()
        h.record(BatterySample(0.0, 80, 80, null))
        h.record(BatterySample(BatteryHistory.KEEP + 60, 79, 80, null))
        assertEquals(listOf(BatteryHistory.KEEP + 60), h.samples.map { it.time })
    }

    @Test fun pushToSample() {
        // 0 % means "not reported": a bud that is off or out of range.
        val b = Battery.of(right = 0x80 or 55, left = 0, case = 70, flags = 0x80)
        val s = BatterySample.of(b, NoiseControl.ANC, 100_000)
        assertTrue(s.left == null && s.right == 55 && s.rightCharging && s.case == 70 && s.noise == 2 && s.time == 100.0)
    }

    @Test fun compactCoding() {
        val s = BatterySample(5.0, 50, null, 20, caseCharging = true, noise = 2)
        val json = s.toJson().toString()
        assertTrue(json, !json.contains("\"r\"") && !json.contains("\"lc\"") && json.contains("\"cc\":true"))
        assertEquals(s, BatterySample.fromJson(Json.parseToJsonElement(json).jsonObject))
    }

    @Test fun storedRoundTrip() {
        val h = BatteryHistory(listOf(BatterySample(1.0, 90, 88, 50, noise = 2), BatterySample(2.0, 89, null, 50, rightCharging = true)))
        assertEquals(h.samples, BatteryHistory.decode(h.encode())!!.samples)
        assertEquals(null, BatteryHistory.decode("not json"))
    }
}
