package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/**
 * A prefilled "new issue" link on GitHub for the report on earbuds without RACE. The app only opens it in the
 * browser: the user reads it there and presses "Create" themself. No token, no API, nothing sent by the app.
 * Mirror of RaceKit's `IssueLink` (same steps, same limit).
 */
data class IssueLink(val url: String, val title: String, val body: String, val shortened: Boolean) {
    companion object {
        const val NEW_ISSUE = "https://github.com/janhurn9400/FlyEQ/issues/new"
        /** GitHub (and some browsers) refuse much longer links; stay well below. */
        const val MAX_LENGTH = 7_500

        private val pretty = Json { prettyPrint = true }

        /**
         * Tries, in order: the full report, the same without indentation, the services without their characteristics,
         * then fewer devices, until the link fits.
         */
        fun unknownEarbuds(report: Diagnostics, maxLength: Int = MAX_LENGTH): IssueLink {
            val unknown = report.unknownDevices
            val model = listOf(unknown?.earbuds, unknown?.devices?.firstOrNull()?.name)
                .mapNotNull { it?.trim() }.firstOrNull { it.isNotEmpty() }
            val title = "Unknown earbuds: ${model ?: "no Airoha RACE"}"
            val intro = "**Earbuds:** ${unknown?.earbuds ?: "–"}\n**Platform:** ${report.platform ?: "–"}\n\n" +
                "Report from FlyEQ (\"Unknown earbuds: create report\"), collected read only.\n"
            val note = "> [!NOTE]\n> The report was shortened to fit into the link. Please attach the saved file `${report.fileName}`.\n"
            // A per-device summary so the reader never has to guess which earbuds a read answer belongs to, and a
            // warning when several pairs were connected at once (issue #13).
            val summary = unknown?.deviceSummaryMarkdown() ?: ""

            val candidates = mutableListOf(json(report, true) to false, json(report, false) to false)
            val reducedDevices = unknown?.devices.orEmpty().map { d ->
                d.copy(services = d.services?.map { it.copy(characteristics = emptyList()) })
            }
            for (n in reducedDevices.size downTo 0) {
                val r = report.copy(unknownDevices = unknown?.copy(devices = reducedDevices.take(n)))
                candidates += json(r, false) to true
            }

            var last: IssueLink? = null
            for ((json, shortened) in candidates) {
                val body = (if (shortened) intro + note else intro) + summary + "\n```json\n" + json + "\n```\n"
                val link = IssueLink(makeUrl(title, body), title, body, shortened)
                if (link.url.length <= maxLength) return link
                last = link
            }
            return last!!
        }

        /**
         * Every "Describe your sound" wish FlyEQ could not read, in one issue: newest first, as many as fit into the
         * link. [app]: version and system. The wishes stand in a code block, so nothing in them acts as Markdown or a
         * mention.
         */
        fun unreadWishes(wishes: List<String>, app: String, maxLength: Int = MAX_LENGTH): IssueLink {
            val lines = wishes.map { it.replace('`', '\'').trim().replace(Regex("\\s+"), " ") }
                .filter { it.isNotEmpty() }.distinctBy { it.lowercase() }
            fun link(count: Int): IssueLink {
                val left = lines.size - count
                val title = "Describe your sound: $count ${if (count == 1) "wish" else "wishes"} not understood"
                val body = "**App:** FlyEQ $app\n\nWishes \"Describe your sound\" did not understand:\n\n```text\n" +
                    lines.take(count).joinToString("\n") + "\n```\n" + if (left > 0) "\n$left older did not fit into the link.\n" else ""
                return IssueLink(makeUrl(title, body), title, body, left > 0)
            }
            var count = lines.size
            while (count > 1 && link(count).url.length > maxLength) count--
            return link(count)
        }

        /** "Report a problem" on the help page. [words]: what was typed there, in a code block so nothing in it acts as Markdown. */
        fun problem(words: String, earbuds: String, firmware: String?, app: String): IssueLink {
            val said = words.replace('`', '\'').trim().take(1_000)
            val title = "Problem with $earbuds"
            val body = "**Earbuds:** $earbuds\n**Firmware:** ${firmware ?: "–"}\n**App:** FlyEQ $app\n\n" +
                "What happens, and with which device (iPhone, Mac, Android)?\n\n```text\n$said\n```\n\nWhat did you try already?\n"
            return IssueLink(makeUrl(title, body), title, body, false)
        }

        fun makeUrl(title: String, body: String) = "$NEW_ISSUE?title=${encode(title)}&body=${encode(body)}"

        /** Percent-encodes everything but the unreserved characters (RFC 3986), as UTF-8. */
        fun encode(s: String): String = buildString {
            for (b in s.toByteArray(Charsets.UTF_8)) {
                val c = b.toInt() and 0xFF
                if (c in 'A'.code..'Z'.code || c in 'a'.code..'z'.code || c in '0'.code..'9'.code || c.toChar() in "-._~") {
                    append(c.toChar())
                } else {
                    append('%').append("%02X".format(c))
                }
            }
        }

        private fun json(report: Diagnostics, prettyPrint: Boolean): String =
            (if (prettyPrint) pretty else Json).encodeToString(JsonObject.serializer(), report.json())
    }
}
