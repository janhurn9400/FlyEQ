package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull
import java.text.Normalizer

/**
 * The preset gallery: community EQs in the FlyEQ repository (`gallery/index.json`), read over HTTPS from GitHub.
 * Each entry is an ordinary `.flyeq` preset with the same validation as an import. Mirror of RaceKit's
 * `PresetGallery`, same vectors (shared/fixtures/gallery.json). Format: shared/preset-format.md › "Gallery".
 */
class PresetGallery(val entries: List<Entry>) {
    /**
     * [github]: the account that submitted it (from the issue, so it is the real author). [description]: what it is
     * for, up to [MAX_DESCRIPTION] characters, empty when missing. [official]: one of FlyEQ's own starter presets.
     */
    data class Entry(
        val id: String, val added: String, val github: String, val description: String, val official: Boolean,
        val preset: SharedPreset,
    )

    /** Entries whose name or author contains [text] (case and accents ignored); all for an empty search. */
    fun search(text: String): List<Entry> {
        val q = fold(text.trim())
        if (q.isEmpty()) return entries
        return entries.filter { e -> listOf(e.preset.name, e.preset.author ?: "", e.github, e.description).any { fold(it).contains(q) } }
    }

    companion object {
        const val FORMAT = "flyeq-gallery"
        const val VERSION = 1
        const val URL = "https://raw.githubusercontent.com/janhurn9400/FlyEQ/main/gallery/index.json"
        const val MAX_FILE_SIZE = 1024 * 1024
        const val MAX_ENTRIES = 1000
        const val MAX_DESCRIPTION = 140

        /** Reads `index.json`; broken, duplicated or invalid entries are left out. Newest first. */
        fun parse(data: ByteArray): PresetGallery {
            if (data.size > MAX_FILE_SIZE) throw PresetError.NotAPreset
            val root = runCatching { Json.parseToJsonElement(String(data, Charsets.UTF_8)) as? JsonObject }.getOrNull()
                ?: throw PresetError.NotAPreset
            if ((root["format"] as? JsonPrimitive)?.takeIf { it.isString }?.content != FORMAT) throw PresetError.NotAPreset
            val version = (root["version"] as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull ?: throw PresetError.NotAPreset
            val list = root["presets"] as? JsonArray ?: throw PresetError.NotAPreset
            if (version > VERSION) throw PresetError.UnsupportedVersion(version)
            val seen = mutableSetOf<String>()
            val out = mutableListOf<Entry>()
            for (item in list.take(MAX_ENTRIES)) {
                val o = item as? JsonObject ?: continue
                val id = (o["id"] as? JsonPrimitive)?.takeIf { it.isString }?.content ?: continue
                val added = (o["added"] as? JsonPrimitive)?.takeIf { it.isString }?.content ?: continue
                val github = (o["github"] as? JsonPrimitive)?.takeIf { it.isString }?.content ?: continue
                if (!isValidID(id) || id in seen || !isValidDate(added) || !isValidLogin(github)) continue
                val preset = (o["preset"] as? JsonObject)?.let { runCatching { SharedPreset.fromJson(it) }.getOrNull() } ?: continue
                seen.add(id)
                val description = cleanDescription((o["description"] as? JsonPrimitive)?.takeIf { it.isString }?.content ?: "")
                val official = (o["official"] as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull ?: false
                out.add(Entry(id, added, github, description, official, preset))
            }
            // Stable sort: newest first, then as listed.
            return PresetGallery(out.sortedByDescending { it.added })
        }

        internal fun isValidID(s: String) = s.length in 1..60 && s.all { it in 'a'..'z' || it in '0'..'9' || it == '-' }

        /** GitHub's rule: 1–39 letters, digits or single inner dashes. */
        internal fun isValidLogin(s: String) = s.length in 1..39 && s.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' } &&
            !s.startsWith("-") && !s.endsWith("-") && "--" !in s

        /** One line, no control characters, at most [MAX_DESCRIPTION] characters. */
        fun cleanDescription(s: String): String =
            s.map { if (it.isISOControl() || it == '\u2028' || it == '\u2029') ' ' else it }.joinToString("")
                .split(' ').filter { it.isNotEmpty() }.joinToString(" ").take(MAX_DESCRIPTION)

        internal fun isValidDate(s: String): Boolean {
            val parts = s.split("-")
            return parts.map { it.length } == listOf(4, 2, 2) && parts.all { p -> p.all { it in '0'..'9' } }
        }

        private fun fold(s: String) =
            Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase()

        /** "Submit to Gallery": a prefilled issue with the preset as `.flyeq` JSON and as a link; the user creates it. */
        fun submission(preset: SharedPreset, description: String): IssueLink {
            val p = preset.validated()
            val about = cleanDescription(description)
            if (about.isEmpty()) throw PresetError.Invalid("description")
            val json = String(p.fileData(), Charsets.UTF_8)
            val title = "Gallery: ${p.name}"
            val body = """
                |Please add this EQ to the FlyEQ gallery.
                |
                |**Name:** ${p.name}
                |**Description:** $about
                |
                |<!-- Your GitHub name is shown in the gallery as the author. -->
                |
                |```json
                |$json
                |```
                |
                |Link: `${p.link()}`
            """.trimMargin()
            return IssueLink(IssueLink.makeUrl(title, body), title, body, shortened = false)
        }
    }
}
