package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The community model table, same as RaceKit (shared/fixtures/clone-models.json, checked by both test suites). */
class CloneModelsTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")

    @Test fun tableMatchesFixture() {
        val models = Json.parseToJsonElement(File(dir, "clone-models.json").readText()).jsonObject["models"]!!.jsonArray
        assertEquals(models.size, CloneModels.all.size)
        models.zip(CloneModels.all).forEach { (j, m) ->
            val o = j.jsonObject
            assertEquals(o["id"]!!.jsonPrimitive.content, m.id)
            assertEquals(o["name"]!!.jsonPrimitive.content, m.name)
            assertEquals(o["builder"]!!.jsonPrimitive.content, m.builder)
            assertEquals(o["app"]!!.jsonPrimitive.content, m.app)
            assertEquals(o["chips"]!!.jsonArray.map { it.jsonPrimitive.content }, m.chips)
            assertEquals(o["features"]!!.jsonArray.map { it.jsonPrimitive.content }, m.features)
            assertEquals(o["guess"]?.jsonPrimitive?.content, m.guess)
            assertEquals(o["headphones"]?.jsonPrimitive?.content == "true", m.headphones)
            if (!m.headphones) assertEquals(o["shape"]!!.jsonPrimitive.content, EarbudShape.of(m).key)
            assertEquals(o["presetNames"]?.jsonArray?.map { it.jsonPrimitive.content }, m.presetNames)
            assertEquals(o["options"]?.jsonArray?.map { it.jsonPrimitive.content }, m.options?.map { it.key })
            assertEquals(o["noiseModes"]?.jsonArray?.map { it.jsonPrimitive.content }, m.noiseModes?.map { it.name.lowercase() })
            assertEquals(o["liveEQ"]?.jsonPrimitive?.content == "true", m.liveEQ)
            assertEquals(o["firmwareProjects"]?.jsonArray?.map { it.jsonPrimitive.content.toInt() } ?: listOf<Int>(), m.firmwareProjects)
            assertEquals(o["deviceProjects"]?.jsonArray?.map { it.jsonPrimitive.content.toInt() } ?: listOf<Int>(), m.deviceProjects)
            assertEquals(o["firmwareMajor"]?.jsonPrimitive?.content?.toInt(), m.firmwareMajor)
            assertEquals(o["bluetoothNames"]?.jsonArray?.map { it.jsonPrimitive.content } ?: listOf<String>(), m.bluetoothNames)
        }
        assertEquals(EarbudShape.PRO_2, EarbudShape.of(null))
        assertEquals(CloneModels.all.size, CloneModels.all.map { it.id }.toSet().size)
    }

    @Test fun detectFromBuds() {
        // The maintainer's buds (AB1571AM, firmware V310.1.705.59) and dduke2's Max (AB1562E, info 09 81 …, no firmware).
        assertEquals("tb-pro2-v5.3", CloneModels.detect("AB1571AM_Earbuds", "V310.1.705.59", null)?.id)
        assertEquals("tb-pro3-v7", CloneModels.detect("AB1571AM_Earbuds", "V310.1.865.10", null)?.id)
        val maxInfo = byteArrayOf(0x09, 0x81.toByte(), 0xAF.toByte(), 0x63, 0x63, 0x05, 0, 0x5C, 0, 0x4E, 0x5D, 0, 0)
        assertEquals("tb-max-v3", CloneModels.detect("AB1562E", null, maxInfo)?.id)
        assertEquals("tb-pro2-v5.2", CloneModels.detect("AB1562AE", "S505_V310.6.505.190", null)?.id)
        assertEquals("tb-pro2-v5.2", CloneModels.detect("AB1562F", "V130.6.52.29", null)?.id)
        assertEquals("tb-max-v3p", CloneModels.detect("AB1561M", "V152.6.230.5", null)?.id)
        assertEquals(null, CloneModels.detect("AB1562F", "V130.6.230.5", null))
        assertEquals(null, CloneModels.detect("AB1571AM", "V310.6.505.190", null))
        assertEquals(null, CloneModels.detect("AB1571AM", "V310.1.999.1", null))
        assertEquals(null, CloneModels.detect("AB1571AM", null, byteArrayOf(0x09, 0x91.toByte())))
        assertEquals(null, CloneModels.detect(null, "V310.1.705.59", null))
    }

    @Test fun candidatesByChipName() {
        val ae = CloneModels.candidates("AB1562AE_Earbuds").map { it.id }
        assertTrue("tb-pro2-v5.2" in ae && "hr-pro2-v5.3" in ae)
        assertTrue(CloneModels.candidates("AB1562AE").none { it.id == "tb-pro3-v6" })  // 1562E is not 1562AE
        assertEquals(listOf("tb-pro3-v7", "tb-pro2-v5.3", "tb-4-v3"), CloneModels.candidates("ab1571am_earbuds").map { it.id })
        assertEquals("tb-pro2-v5.2", CloneModels.candidates("AB1562E_Earbuds").first().id)  // Issue #1
        assertTrue(CloneModels.candidates(null).isEmpty())
        assertTrue(CloneModels.candidates("AB1585").isEmpty())
        assertEquals(6, CloneModels.candidatesForGuess("huilian").size)
        assertEquals(listOf("jenny-pro3-se"), CloneModels.candidatesForGuess("xiaobai").map { it.id })
    }

    @Test fun detectByBluetoothName() {
        fun model(name: String?, guess: String?) = CloneModels.detect(UnknownDevice(name = name, source = "scan", guess = guess))?.id
        assertEquals("bes-pro2-cs", model("CsPro2 Hyb", "bes"))
        assertEquals("bes-pro2-cs", model("CsPro2 Hybird", null))
        assertEquals(null, model("CsPro2 Hyb", "huilian"))
        assertEquals(null, model("CsMax", "bes"))
        assertEquals(null, model(null, "bes"))
    }

    @Test fun reportEntry() {
        assertEquals("""{"builder":"HR","id":"hr-pro2-v5.3","name":"Pro 2 V5.3 HR"}""", CloneModels.report("hr-pro2-v5.3").toString())
        assertEquals("""{"id":"unknown"}""", CloneModels.report("unknown").toString())
        assertEquals("""{"id":"unknown"}""", CloneModels.report("not-in-table").toString())
        assertEquals(listOf("eq", "touch"), CloneModels.model("tb-4-v2")!!.features)
    }
}
