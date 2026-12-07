package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The preset gallery, same vectors as RaceKit (shared/fixtures/gallery.json), plus the real gallery. */
class PresetGalleryTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "gallery.json").readText()).jsonObject

    private fun bytes(key: String) = fixture[key]!!.toString().toByteArray()

    @Test fun keepsOnlyValidEntriesNewestFirst() {
        val g = PresetGallery.parse(bytes("index"))
        assertEquals(fixture["expectIDs"]!!.jsonArray.map { it.jsonPrimitive.content }, g.entries.map { it.id })
        assertEquals(fixture["expectOfficial"]!!.jsonArray.map { it.jsonPrimitive.content }, g.entries.filter { it.official }.map { it.id })
        for ((id, text) in fixture["expectDescriptions"]!!.jsonObject) {
            assertEquals(id, text.jsonPrimitive.content, g.entries.first { it.id == id }.description)
        }
        assertEquals("some-one", g.entries.first { it.id == "new-one" }.github)
        val clamped = g.entries.first { it.id == "clamped" }
        assertEquals(SharedPreset.Curve.Basic(fixture["expectClampedTone"]!!.jsonArray.map { it.jsonPrimitive.int }), clamped.preset.curve)
        val search = fixture["search"]!!.jsonObject
        assertEquals(search["ids"]!!.jsonArray.map { it.jsonPrimitive.content },
            g.search(search["query"]!!.jsonPrimitive.content).map { it.id })
        assertEquals(g.entries.size, g.search("  ").size)
    }

    @Test fun rejectsOtherFilesAndNewerVersions() {
        assertEquals(PresetError.UnsupportedVersion(2), runCatching { PresetGallery.parse(bytes("newerVersion")) }.exceptionOrNull())
        assertThrows(PresetError.NotAPreset::class.java) { PresetGallery.parse("[]".toByteArray()) }
        assertThrows(PresetError.NotAPreset::class.java) { PresetGallery.parse("{\"format\":\"flyeq-preset\"}".toByteArray()) }
    }

    @Test fun theRealGalleryIsValid() {
        val file = File(dir, "../../gallery/index.json")
        val raw = Json.parseToJsonElement(file.readText()) as JsonObject
        val g = PresetGallery.parse(file.readBytes())
        assertTrue(g.entries.isNotEmpty())
        assertEquals("every entry of gallery/index.json must be valid", raw["presets"]!!.jsonArray.size, g.entries.size)
    }

    @Test fun submissionCarriesThePresetAsFileAndLink() {
        val p = SharedPreset("Warm Vocals", "u/example", 2, SharedPreset.Curve.Basic(listOf(2, 1, -1)))
        assertEquals(PresetError.Invalid("description"), runCatching { PresetGallery.submission(p, " \n ") }.exceptionOrNull())
        val issue = PresetGallery.submission(p, "Warm\nvocals for folk")
        assertTrue(issue.body.contains("**Description:** Warm vocals for folk"))
        assertEquals("Gallery: Warm Vocals", issue.title)
        assertTrue(issue.body.contains(p.link()))
        assertTrue(issue.url.startsWith(IssueLink.NEW_ISSUE + "?title=Gallery"))
        val block = issue.body.substringAfter("```json\n").substringBefore("\n```")
        assertEquals(p.validated(), SharedPreset.fromFileData(block.toByteArray()))
    }
}
