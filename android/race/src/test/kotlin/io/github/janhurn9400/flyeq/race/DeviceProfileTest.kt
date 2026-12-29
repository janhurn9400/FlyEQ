package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

/** Same cases as RaceKit (shared/fixtures/device-profiles.json). */
class DeviceProfileTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "device-profiles.json").readText()).jsonObject

    private fun JsonObject.str(k: String): String? = this[k]?.let { if (it is JsonNull) null else it.jsonPrimitive.content }

    private val profiles = fixture["profiles"]!!.jsonArray.map { it.jsonObject }.map { p ->
        DeviceProfile(name = p.str("name")!!, nameIsAuto = false, linkIDs = p["linkIDs"]!!.jsonArray.map { it.jsonPrimitive.content },
                      bluetoothName = p.str("bluetoothName"), chip = p.str("chip")) to p.str("model")
    }
    private val list = profiles.map { it.first }

    private fun expected(c: JsonObject, list: List<DeviceProfile>): ProfileMatch {
        val id = c.str("profile")?.let { n -> list.first { it.name == n }.id }
        return when (c.str("match")) {
            "known" -> ProfileMatch.Known(id!!)
            "adopt" -> ProfileMatch.Adopt(id ?: list[0].id)
            "ask" -> ProfileMatch.Ask(id!!)
            else -> ProfileMatch.New
        }
    }

    @Test fun find() {
        for (c in fixture["find"]!!.jsonArray.map { it.jsonObject }) {
            val match = ProfileMatch.find(c.str("linkID")!!, c.str("name")!!, c.str("chip"), list)
            assertEquals(c.str("case"), expected(c, list), match)
        }
    }

    @Test fun candidates() {
        val models = profiles.mapNotNull { (p, m) -> m?.let { p.id to it } }.toMap()
        for (c in fixture["candidates"]!!.jsonArray.map { it.jsonObject }) {
            val found = ProfileMatch.candidates(c.str("name")!!, c.str("chip"), c.str("model"), list, models)
            assertEquals(c.str("case"), c["expect"]!!.jsonArray.map { it.jsonPrimitive.content }, found.map { it.name })
        }
    }

    @Test fun unclaimed() {
        for (c in fixture["unclaimed"]!!.jsonArray.map { it.jsonObject }) {
            val old = DeviceProfile(name = "My Earbuds", chip = c.str("chip"))
            assertEquals(c.str("case"), expected(c, listOf(old)), ProfileMatch.find(c.str("linkID")!!, c.str("name")!!, c.str("earbudsChip"), listOf(old)))
        }
    }

    @Test fun jsonRoundTrip() {
        val p = DeviceProfile(name = "Gym", linkIDs = listOf("bt:aa"), chip = "AB1571AM_Earbuds", presetCount = 3, lastSeen = 5)
        assertEquals(listOf(p), DeviceProfile.listFromJson(DeviceProfile.listToJson(listOf(p))))
        assertEquals(emptyList<DeviceProfile>(), DeviceProfile.listFromJson("not json"))
    }

    @Test fun colorRoundTrip() {
        val p = DeviceProfile(name = "Max", color = HeadsetColor.BLUE.id, reportedColor = HeadsetColor.STARLIGHT.id)
        assertEquals(p, DeviceProfile.fromJson(p.toJson()))
        // Profiles stored before colours existed.
        assertEquals(null, DeviceProfile.fromJson(JsonObject(p.toJson() - "color" - "reportedColor"))?.color)
    }
}
